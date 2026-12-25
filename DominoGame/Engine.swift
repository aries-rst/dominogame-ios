import Foundation

/// A double-six tile, a <= b, id = a * 7 + b.
struct Tile: Hashable, Codable {
    let a: Int, b: Int
    init(_ a: Int, _ b: Int) { self.a = min(a, b); self.b = max(a, b) }
    init(id: Int) { a = id / 7; b = id % 7 }
    var id: Int { a * 7 + b }
    var pips: Int { a + b }
    var double: Bool { a == b }
    static let all: [Tile] = (0...6).flatMap { a in (a...6).map { Tile(a, $0) } }
}

/// The four games. Partners (kozel): 4 players, pairs 0+2 and 1+3, the losing pair collects points, the pair that reaches 101 loses.
/// Block and Draw: the winner of the round scores the pips of the others, up to 100. All Fives: multiples of five, a spinner, up to 150.
enum Variant: String, Codable, CaseIterable {
    case kozel, block, draw, fives
    var teams: Bool { self == .kozel }
    var draws: Bool { self == .draw || self == .fives }
    var fives5: Bool { self == .fives }
    var target: Int { self == .kozel ? 101 : self == .fives ? 150 : 100 }
}

/// A tile on one arm of the line: `open` is the number facing out, `touch` the one joined to the previous tile.
struct ArmItem: Codable, Equatable { let t: Tile, open: Int, touch: Int }
/// Arms: 0 left, 1 right, 2 up, 3 down (up and down only from a spinner); -1 is the first tile.
struct Move: Codable, Equatable { let id: Int, arm: Int }

struct RoundResult: Codable, Equatable {
    var winner: Int, fish: Bool, points: Int, to: Int, eggs: Bool, hands: [Int]
}

struct Event: Codable, Equatable {
    enum Kind: String, Codable { case play, draw, pass, domino, fish }
    let kind: Kind, p: Int
    var scored = 0
}

enum Act: Equatable { case play(Move), draw, pass }

struct Pending: Equatable { enum Kind: String, Codable { case play, draw, pass }; let kind: Kind, p: Int }

final class Match {
    let variant: Variant, n: Int
    private let rnd: (Int) -> Int
    private(set) var scores: [Int]
    private(set) var round = 0, leader = -1, eggs = 0
    private(set) var over = false, winner = -1
    // the round
    private(set) var hands: [[Tile]] = []
    private(set) var bone: [Tile] = []
    private(set) var arms: [[ArmItem]] = [[], [], [], []]
    private(set) var first: Tile? = nil
    private(set) var spinner = false
    private(set) var ends = [0, 0, 0, 0], endDouble = [false, false, false, false]
    private(set) var turn = 0, passes = 0
    private var lastPlayer = -1
    private(set) var roundOver = false
    private(set) var result: RoundResult? = nil
    private(set) var last: Event? = nil
    private(set) var mustLead: Int? = nil
    /// Numbers (as bits) that a player is known not to have: he passed or had to draw when they were open.
    private(set) var lack: [Int] = []

    init(_ v: Variant, players: Int, rnd: @escaping (Int) -> Int = { Int.random(in: 0..<$0) }) {
        variant = v; n = v.teams ? 4 : min(4, max(2, players)); self.rnd = rnd
        scores = Array(repeating: 0, count: v.teams ? 2 : n)
    }
    /// A copy for the bot, which thinks in the background.
    init(_ o: Match) {
        variant = o.variant; n = o.n; rnd = o.rnd; scores = o.scores; round = o.round; leader = o.leader; eggs = o.eggs; over = o.over; winner = o.winner
        hands = o.hands; bone = o.bone; arms = o.arms; first = o.first; spinner = o.spinner; ends = o.ends; endDouble = o.endDouble; turn = o.turn; passes = o.passes
        lastPlayer = o.lastPlayer; roundOver = o.roundOver; result = o.result; last = o.last; mustLead = o.mustLead; lack = o.lack
    }

    func slot(_ p: Int) -> Int { variant.teams ? p % 2 : p }

    func newRound() {
        var set = Tile.all
        for i in stride(from: set.count - 1, to: 0, by: -1) { set.swapAt(i, rnd(i + 1)) }
        hands = Array(repeating: [], count: n); lack = Array(repeating: 0, count: n)
        for _ in 0..<(variant.draws && n > 2 ? 5 : 7) { for p in 0..<n { hands[p].append(set.removeLast()) } }
        bone = set; arms = [[], [], [], []]; first = nil; spinner = false; passes = 0; lastPlayer = -1; roundOver = false; result = nil; last = nil; mustLead = nil
        round += 1
        if round == 1 || leader < 0 {
            if variant == .kozel {
                for p in 0..<n where hands[p].contains(Tile(1, 1)) { turn = p; mustLead = 8 }
            } else {
                var best = -1
                for p in 0..<n { for t in hands[p] { let v = t.double ? 100 + t.a : t.pips; if v > best { best = v; turn = p; mustLead = t.id } } }
            }
        } else { turn = leader }
    }

    var openArms: [Int] { first == nil ? [] : spinner && !arms[0].isEmpty && !arms[1].isEmpty ? [0, 1, 2, 3] : [0, 1] }

    func moves(_ p: Int) -> [Move] {
        if roundOver { return [] }
        if first == nil { return hands[p].filter { mustLead == nil || $0.id == mustLead }.map { Move(id: $0.id, arm: -1) } }
        let l = openArms
        return hands[p].flatMap { t in l.filter { t.a == ends[$0] || t.b == ends[$0] }.map { Move(id: t.id, arm: $0) } }
    }

    /// Sum of the open ends (All Fives): a double at an end counts twice, an uncovered side of the spinner counts the spinner.
    private var endsSum: Int {
        guard let f = first else { return 0 }
        func end(_ a: Int) -> Int { endDouble[a] ? 2 * ends[a] : ends[a] }
        if spinner {
            if arms[0].isEmpty && arms[1].isEmpty { return 2 * f.a }
            var s = (0..<4).filter { !arms[$0].isEmpty }.map(end).reduce(0, +)
            if arms[0].isEmpty || arms[1].isEmpty { s += 2 * f.a }
            return s
        }
        if arms[0].isEmpty && arms[1].isEmpty { return f.double ? 2 * f.a : f.pips }
        return end(0) + end(1)
    }

    var pending: Pending? {
        if over || round == 0 || roundOver { return nil }
        if !moves(turn).isEmpty { return Pending(kind: .play, p: turn) }
        return Pending(kind: variant.draws && first != nil && !bone.isEmpty ? .draw : .pass, p: turn)
    }

    func legal(_ p: Int, _ a: Act) -> Bool {
        guard let w = pending, w.p == p else { return false }
        switch a {
        case .play(let m): return w.kind == .play && moves(p).contains(m)
        case .draw: return w.kind == .draw
        case .pass: return w.kind == .pass
        }
    }

    private var openNumbers: Int { openArms.reduce(0) { $0 | 1 << ends[$1] } }

    func make(_ p: Int, _ a: Act) {
        switch a {
        case .draw: lack[p] = openNumbers; hands[p].append(bone.removeLast()); last = Event(kind: .draw, p: p)
        case .pass:
            lack[p] |= openNumbers; passes += 1; last = Event(kind: .pass, p: p)
            if passes >= n { endRound(-1, fish: true); return }
            turn = (p + 1) % n
        case .play(let m):
            let t = Tile(id: m.id)
            hands[p].removeAll { $0 == t }
            put(t, m.arm)
            var scored = 0
            if variant.fives5 { let s = endsSum; if s > 0 && s % 5 == 0 { scored = s; scores[slot(p)] += s } }
            passes = 0; lastPlayer = p
            last = Event(kind: .play, p: p, scored: scored)
            if hands[p].isEmpty { endRound(p, fish: false); return }
            if variant.fives5 && scores[slot(p)] >= variant.target { endRound(p, fish: false, reached: true); return }
            turn = (p + 1) % n
        }
    }

    private func put(_ t: Tile, _ arm: Int) {
        if first == nil {
            first = t; mustLead = nil; spinner = variant.fives5 && t.double
            ends = [t.a, t.b, t.a, t.a]; endDouble = [t.double, t.double, false, false]
        } else {
            let v = ends[arm], other = t.a == v ? t.b : t.a
            arms[arm].append(ArmItem(t: t, open: other, touch: v)); ends[arm] = other; endDouble[arm] = t.double
        }
    }

    private func endRound(_ seat: Int, fish: Bool, reached: Bool = false) {
        roundOver = true
        let h = hands.map { $0.reduce(0) { $0 + $1.pips } }
        var w = seat, points = 0, to = -1, egg = false
        let scored = last?.scored ?? 0
        if reached { to = slot(seat) }
        else if variant.teams {
            let tp = [h[0] + h[2], h[1] + h[3]]
            if !fish { to = 1 - seat % 2; points = tp[to] + eggs; eggs = 0; leader = seat }
            else {
                if tp[0] == tp[1] { egg = true; eggs += tp[0] + tp[1] } else { to = tp[0] > tp[1] ? 0 : 1; points = tp[0] + tp[1] + eggs; eggs = 0 }
                leader = max(0, lastPlayer)
                w = to >= 0 ? 1 - to : -1
            }
            if to >= 0 { scores[to] += points }
        } else {
            if fish { let m = h.min()!, l = h.indices.filter { h[$0] == m }; w = l.count == 1 ? l[0] : -1 }
            if w >= 0 {
                points = h.reduce(0, +) - h[w]
                if variant.fives5 { points = Int((Double(points) / 5).rounded()) * 5 }
                to = w; scores[w] += points; leader = w
            } else { leader = max(0, lastPlayer) }
        }
        result = RoundResult(winner: w, fish: fish, points: points, to: to, eggs: egg, hands: h)
        last = Event(kind: fish ? .fish : .domino, p: seat, scored: scored)
        if variant.teams { if let l = scores.firstIndex(where: { $0 >= variant.target }) { over = true; winner = 1 - l } }
        else if let b = scores.max(), b >= variant.target { over = true; winner = scores.firstIndex(of: b)! }
    }

    // MARK: Bots: 0 easy, 1 medium, 2 hard, 3 master

    func botAct(_ level: Int, seconds: Double = 0.6) -> Act? {
        guard let w = pending else { return nil }
        switch w.kind { case .draw: return .draw; case .pass: return .pass; case .play: break }
        let ms = moves(w.p)
        if level >= 3 { var m = Master(); return .play(m.choose(self, w.p, seconds)) }
        if level == 0 && Bool.random() { return .play(ms.randomElement()!) }
        var best = ms[0], bv = -1e9
        for m in ms {
            let t = Tile(id: m.id)
            var v = Double(t.pips + (t.double ? 4 : 0))
            if level >= 1 && variant.fives5 { let c = Match(self); c.hands = []; c.put(t, m.arm); let s = c.endsSum; if s % 5 == 0 { v += Double(s * 3) } }
            if level == 2 && first != nil {
                let other = t.a == ends[m.arm] ? t.b : t.a
                v += Double(hands[w.p].filter { $0.a == other || $0.b == other }.count * 2)
            }
            v += Double.random(in: 0..<(level == 0 ? 6 : 0.5))
            if v > bv { bv = v; best = m }
        }
        return .play(best)
    }
}

/// What one seat sees: its own tiles, the numbers of tiles of the others, the line and the moves it may make.
struct Seen: Codable {
    var n: Int, me: Int
    var names: [String]           // "" is a bot
    var counts: [Int], hand: [Tile]
    var first: Tile?, spinner: Bool, arms: [[ArmItem]], ends: [Int], bone: Int
    var scores: [Int], eggs: Int
    var turn: Int, kind: Pending.Kind?
    var moves: [Move], mustLead: Int?
    var roundOver: Bool, result: RoundResult?, over: Bool, winner: Int
    var variant: Variant, round: Int, game: Int
    var event: Event?, seq: Int
    /// The tiles left in every hand are open after the round.
    var open: [[Tile]]?

    var myTurn: Bool { turn == me && kind != nil && !roundOver }
    var canPlay: Bool { myTurn && kind == .play }
    func playable(_ id: Int) -> Bool { canPlay && moves.contains { $0.id == id } }
    func slot(_ p: Int) -> Int { variant.teams ? p % 2 : p }
    var mySlot: Int { slot(me) }

    init(_ m: Match, me: Int, names: [String], game: Int, seq: Int) {
        let w = m.pending
        n = m.n; self.me = me; self.names = names; counts = m.hands.map { $0.count }; hand = m.hands[me]; first = m.first; spinner = m.spinner
        arms = m.arms; ends = m.ends; bone = m.bone.count; scores = m.scores; eggs = m.eggs; turn = w?.p ?? -1; kind = w?.kind
        moves = w?.p == me && w?.kind == .play ? m.moves(me) : []; mustLead = m.mustLead; roundOver = m.roundOver; result = m.result
        over = m.over; winner = m.winner; variant = m.variant; round = m.round; self.game = game; event = m.last; self.seq = seq
        open = m.roundOver ? m.hands : nil
    }
}
