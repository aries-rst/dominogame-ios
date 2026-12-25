import SwiftUI
import MultipeerConnectivity

/// Settings of the next game and the results, kept on the phone.
enum Store {
    private static let d = UserDefaults.standard
    private static func get<T: Decodable>(_ key: String) -> T? { d.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func set<T: Encodable>(_ key: String, _ v: T) { if let x = try? JSONEncoder().encode(v) { d.set(x, forKey: key) } }

    struct Options: Codable {
        var variant = Variant.kozel, players = 2, level = 1
        var seats: Int { variant.teams ? 4 : players }
    }
    static var options: Options { get { get("options.v2") ?? Options() } set { set("options.v2", newValue) } }
    /// "game.level" or "game.net" -> won, lost
    static var results: [String: [Int]] { get { get("results.v2") ?? [:] } set { set("results.v2", newValue) } }
    static func record(_ v: Variant, _ level: Int?, _ won: Bool) {
        guard !Shots.active else { return }
        let key = v.rawValue + "." + (level.map { "\($0)" } ?? "net")
        var all = results, a = all[key] ?? [0, 0]
        a[won ? 0 : 1] += 1; all[key] = a; results = all
    }
}

struct Dialog: Identifiable {
    struct Item: Identifiable { let id = UUID(); let label: String; var primary = false; var run: () -> Void = {} }
    let id = UUID()
    var icon: String? = nil
    var title: String? = nil
    var body: String? = nil
    var sub: String? = nil
    var share: String? = nil
    var buttons: [Item]
}

/// One table: the player and bots, or phones nearby (this phone keeps the tiles or is a guest).
final class Game: ObservableObject {
    enum Role { case local, host, guest }
    let role: Role
    let options: Store.Options
    private let net: Net?
    private var match: Match?
    private var peers: [MCPeerID?] = []      // seat -> the guest who sits there
    private var names: [String]
    private var number = 0, seq = 0, gen = 0, turnId = 0
    private var recorded = -1, shownRound = ""
    private var started = false

    @Published private(set) var view: Seen?
    @Published private(set) var sel: Int? = nil
    @Published private(set) var hint: Move? = nil
    @Published private(set) var bubbles: [Int: String] = [:]
    @Published private(set) var thinking = false
    @Published var dialog: Dialog? = nil
    @Published var toast: String? = nil
    @Published var leave = false

    init(_ o: Store.Options) { role = .local; options = o; net = nil; names = Array(repeating: "", count: o.seats) }
    init(host n: Net, _ o: Store.Options) {
        role = .host; net = n
        let l = n.tableNames; var o = o; o.players = max(o.players, l.count); options = o
        names = (0..<o.seats).map { $0 < l.count ? l[$0] : "" }
        peers = (0..<o.seats).map { $0 > 0 && $0 < l.count ? n.guests[$0 - 1] : nil }
    }
    init(guest n: Net) { role = .guest; net = n; options = Store.Options(); names = [] }

    func begin() {
        guard !started else { return }
        started = true
        net?.onMessage = { [weak self] p, m in self?.receive(p, m) }
        net?.onLost = { [weak self] p in self?.lost(p) }
        if role == .host { net?.close() }
        if role != .guest && match == nil { newMatch() }
    }
    func stop() { gen += 1; thinking = false; if role != .local { net?.leave() } }

    private func after(_ sec: Double, _ run: @escaping (Game) -> Void) {
        let g = gen
        DispatchQueue.main.asyncAfter(deadline: .now() + sec) { [weak self] in guard let self = self, self.gen == g else { return }; run(self) }
    }
    func say(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in if self?.toast == text { self?.toast = nil } }
    }
    private func bubble(_ p: Int, _ text: String) {
        bubbles[p] = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in if self?.bubbles[p] == text { self?.bubbles[p] = nil } }
    }
    func seatName(_ p: Int) -> String {
        guard let v = view else { return "" }
        if p == v.me { return k("you") }
        let n = v.names.indices.contains(p) ? v.names[p] : ""
        if !n.isEmpty { return n }
        return v.variant.teams && role == .local && p == 2 ? k("partner") : k("bot") + " \(p)"
    }
    /// "Us" and "Them" in a game of pairs, otherwise the name of the player.
    func slotName(_ s: Int) -> String { guard let v = view else { return "" }; return v.variant.teams ? k(s == v.mySlot ? "we" : "they") : seatName(s) }

    // MARK: The table

    func newMatch() {
        number += 1
        match = Match(options.variant, players: options.seats)
        nextRound()
    }
    func nextRound() {
        guard let m = match, !m.over else { return }
        gen += 1; thinking = false; sel = nil; hint = nil; bubbles = [:]; dialog = nil
        m.newRound()
        publish()
        if let id = m.mustLead { say(m.variant == .kozel ? k("first11") : k("firstHi", ["p": seatName(m.turn), "t": tileName(Tile(id: id))])) }
        run(extra: 0.7)
    }

    private func isBot(_ p: Int) -> Bool { p != 0 && (peers.indices.contains(p) ? peers[p] == nil : true) }

    /// Shows the table on this phone and sends every guest what that seat may see.
    private func publish() {
        guard let m = match else { return }
        seq += 1
        for (p, x) in peers.enumerated() { if let x = x { net?.send(NetMsg(kind: .seen, seen: Seen(m, me: p, names: names, game: number, seq: seq)), to: x) } }
        show(Seen(m, me: 0, names: names, game: number, seq: seq))
    }

    private func show(_ v: Seen) {
        withAnimation(.easeOut(duration: 0.3)) { view = v }
        if let e = v.event {
            switch e.kind {
            case .play, .domino: Sfx.shared.play("move"); if e.scored > 0 { bubble(e.p, "+\(e.scored)") }
            case .pass: bubble(e.p, k("pass"))
            case .draw: bubble(e.p, k("drew")); Sfx.shared.play("tick")
            case .fish: break
            }
        }
        if let s = sel, !v.hand.contains(where: { $0.id == s }) { sel = nil }
        if let h = hint, !v.hand.contains(where: { $0.id == h.id }) { hint = nil }
        let key = "\(v.game):\(v.round)"
        if v.roundOver && shownRound != key { shownRound = key; roundEnd(v) }
    }

    /// The next step of the bots; a newer call replaces the one still waiting.
    private func run(extra: Double = 0) {
        turnId += 1
        let id = turnId
        guard let m = match, let w = m.pending, isBot(w.p) else { return }
        let fast = Theme.shared.fast, copy = Match(m), g = gen, lv = options.level, t0 = Date(), pause = (fast ? 0.35 : 0.8) + extra
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let a = copy.botAct(lv, seconds: fast ? 0.3 : 0.6)
            DispatchQueue.main.async {
                guard let self = self, self.gen == g, self.turnId == id else { return }
                self.after(max(0, pause + t0.timeIntervalSinceNow)) { g in
                    guard g.turnId == id else { return }
                    if let a = a, m.legal(w.p, a) { m.make(w.p, a); g.publish() }
                    g.run()
                }
            }
        }
    }

    private func act(_ a: Act) {
        guard !thinking else { return }
        sel = nil; hint = nil
        if role == .guest {
            switch a {
            case .play(let m): net?.send(NetMsg(kind: .play, move: m))
            case .draw: net?.send(NetMsg(kind: .draw))
            case .pass: net?.send(NetMsg(kind: .pass))
            }
            return
        }
        guard let m = match, m.legal(0, a) else { return }
        m.make(0, a); publish(); run()
    }

    // MARK: The player

    func tap(_ t: Tile) {
        guard let v = view, !thinking, !v.roundOver else { return }
        guard v.playable(t.id) else {
            if v.myTurn { say(k(v.kind == .draw ? "mustDraw" : v.kind == .pass ? "mustPass" : "notThis")); Sfx.shared.play("err") }
            return
        }
        let ms = v.moves.filter { $0.id == t.id }
        if ms.count == 1 { act(.play(ms[0])) } else { withAnimation(.easeOut(duration: 0.15)) { sel = sel == t.id ? nil : t.id }; Sfx.shared.play("tick") }
    }
    func tapEnd(_ arm: Int) { if let v = view, let m = v.moves.first(where: { $0.id == sel && $0.arm == arm }) { act(.play(m)) } }
    func draw() { act(.draw) }
    func pass() { act(.pass) }

    var canHint: Bool { role == .local && view?.canPlay == true && !thinking }
    func askHint() {
        guard canHint else { return }
        Task { @MainActor in Ads.rewardedHint { [weak self] in self?.showHint() } }
    }
    private func showHint() {
        guard canHint, let m = match else { return }
        thinking = true
        let copy = Match(m), g = gen
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let a = copy.botAct(3, seconds: 0.7)
            DispatchQueue.main.async {
                guard let self = self, self.gen == g else { return }
                self.thinking = false
                if case .play(let x)? = a { withAnimation { self.hint = x; if x.arm >= 0 { self.sel = x.id } } }
            }
        }
    }

    // MARK: The end of a round and of the game

    private func roundEnd(_ v: Seen) {
        guard let r = v.result else { return }
        let won: Bool? = v.variant.teams ? (r.eggs || r.to < 0 ? nil : r.to != v.mySlot) : r.winner < 0 ? nil : r.winner == v.me
        if v.over && recorded != v.game { recorded = v.game; Store.record(v.variant, role == .local ? options.level : nil, v.winner == v.mySlot) }
        Sfx.shared.play(v.over ? (v.winner == v.mySlot ? "win" : "lose") : won == true ? "win" : won == false ? "err" : "tick")
        after(1.4) { g in if g.view?.game == v.game && g.view?.round == v.round { g.showEnd(v, r, won) } }
    }

    private func showEnd(_ v: Seen, _ r: RoundResult, _ won: Bool?) {
        var icon: String, title: String
        if r.fish { icon = r.eggs ? "🥚" : won == true ? "🎉" : "🐟"; title = k("fish") }
        else if v.variant.teams { icon = won == true ? "🎉" : "😕"; title = k(won == true ? "roundWinTeam" : "roundLoseTeam") }
        else if r.winner == v.me || r.to == v.me { icon = "🎉"; title = k("roundWinYou") }
        else { icon = "🏁"; title = k("roundWin", ["p": seatName(max(0, r.to))]) }
        var lines: [String] = []
        if r.fish { lines.append(k("fishText")) }
        if v.variant.teams {
            let mine = r.hands.indices.filter { v.slot($0) == v.mySlot }.reduce(0) { $0 + r.hands[$1] }
            lines.append(k("onHands") + ": " + k("we") + " \(mine) · " + k("they") + " \(r.hands.reduce(0, +) - mine)")
        } else { lines += (0..<v.n).map { seatName($0) + " — " + k("onHands").lowercased() + ": \(r.hands[$0])" } }
        if r.eggs { lines.append(k("eggs")) } else if r.points > 0 && r.to >= 0 { lines.append(k("pointsTo", ["n": r.points, "p": slotName(r.to)])) }
        let score = k("score") + ": " + v.scores.indices.map { slotName($0) + " \(v.scores[$0])" }.joined(separator: " · ") + " / \(v.variant.target)"
        var items: [Dialog.Item] = [], share: String? = nil, sub = score
        if v.over {
            let w = v.winner == v.mySlot
            icon = w ? "🏆" : v.variant.teams ? "🐐" : "😕"
            title = k(v.variant.teams ? (w ? "kozelWin" : "kozelLose") : w ? "matchWin" : "matchLose")
            if !v.variant.teams && !w { lines.append(k("matchOf", ["p": slotName(v.winner)])) }
            if w { share = k("title") + " — " + title + "\n" + k(v.variant.rawValue) + " · " + score + "\n" + UpdateCheck.page.absoluteString }
            let ad: (@escaping () -> Void) -> Void = { [weak self] f in if self?.role == .local { Task { @MainActor in Ads.afterGame(then: f) } } else { f() } }
            if role != .guest { items.append(.init(label: k("rematch"), primary: true) { [weak self] in ad { self?.newMatch() } }) }
            items.append(.init(label: k("menu"), primary: role == .guest) { [weak self] in ad { self?.leave = true } })
        } else if role == .guest { items.append(.init(label: k("ok"), primary: true)) }
        else { items.append(.init(label: k("nextRound"), primary: true) { [weak self] in self?.nextRound() }) }
        if role == .guest { sub += "\n" + k("netWaitHost") }
        dialog = Dialog(icon: icon, title: title, body: lines.joined(separator: "\n"), sub: sub, share: share, buttons: items)
    }

    /// Leaving an unfinished game counts as a loss.
    func askLeave() {
        guard let v = view, !v.over else { leave = true; return }
        dialog = Dialog(body: k("homeQ"), buttons: [.init(label: k("yes"), primary: true) { [weak self] in self?.giveUp(v); self?.leave = true }, .init(label: k("cancel")) { [weak self] in self?.again() }])
    }
    /// The end of the round was hidden by the question.
    private func again() { if let v = view, v.roundOver, let r = v.result { showEnd(v, r, v.variant.teams ? (r.to < 0 ? nil : r.to != v.mySlot) : r.winner < 0 ? nil : r.winner == v.me) } }
    func restart() { if let v = view, !v.over { giveUp(v) }; newMatch() }
    private func giveUp(_ v: Seen) {
        guard recorded != v.game else { return }
        recorded = v.game; Store.record(v.variant, role == .local ? options.level : nil, false)
    }

    // MARK: Nearby play

    private func receive(_ p: MCPeerID, _ m: NetMsg) {
        if role == .guest {
            guard m.kind == .seen, let v = m.seen else { return }
            if v.game != view?.game || v.round != view?.round { dialog = nil; sel = nil; bubbles = [:] }
            show(v); return
        }
        guard let d = match, let seat = peers.firstIndex(of: p) else { return }
        let a: Act
        switch m.kind {
        case .play: guard let x = m.move else { return }; a = .play(x)
        case .draw: a = .draw
        case .pass: a = .pass
        default: return
        }
        if d.legal(seat, a) { d.make(seat, a); publish(); run() } else { publish() }
    }
    private func lost(_ p: MCPeerID) {
        if role == .guest {
            gen += 1; Sfx.shared.play("err")
            dialog = Dialog(icon: "👋", body: k("netHostLeft"), buttons: [.init(label: k("menu"), primary: true) { [weak self] in self?.leave = true }])
            return
        }
        guard let seat = peers.firstIndex(of: p) else { return }
        say(k("netBotSeat", ["p": names[seat]]))
        peers[seat] = nil; names[seat] = ""
        publish()
        if let w = match?.pending, w.p == seat { run() }
    }

    // MARK: Texts

    var status: String {
        guard let v = view, !v.roundOver else { return "" }
        if v.canPlay { return sel != nil ? k("chooseEnd") : v.mustLead.map { k("leadWith", ["t": tileName(Tile(id: $0))]) } ?? k("yourTurn") }
        if v.myTurn { return k(v.kind == .draw ? "mustDraw" : "mustPass") }
        return v.turn >= 0 ? k("waitP", ["p": seatName(v.turn)]) : ""
    }

    #if DEBUG
    /// A game in progress for the pictures: a long line and the player to move with a choice of two ends.
    func demo() {
        started = true; number = 1
        for _ in 0..<600 {
            let m = Match(options.variant, players: options.seats)
            m.newRound()
            for _ in 0..<150 {
                guard let w = m.pending else { if m.over { break }; m.newRound(); continue }
                let on = 1 + m.arms.reduce(0) { $0 + $1.count }
                if w.p == 0 && w.kind == .play && m.round > 1 && on >= 9 && on <= 14 && m.hands[0].count >= 3, let x = m.moves(0).first(where: { a in m.moves(0).contains { $0.id == a.id && $0.arm != a.arm } }) {
                    match = m; publish(); sel = x.id; return
                }
                if let a = m.botAct(1) { m.make(w.p, a) }
            }
        }
        match = Match(options.variant, players: options.seats); match?.newRound(); publish()
    }
    #endif
}
