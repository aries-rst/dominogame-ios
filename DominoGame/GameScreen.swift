import SwiftUI

/// A tile flies in from the place it was played from.
private struct Fly: ViewModifier {
    let by: CGSize, scale: CGFloat, opacity: Double
    func body(content: Content) -> some View { content.scaleEffect(scale).offset(by).opacity(opacity) }
}

struct GameScreen: View {
    @ObservedObject var game: Game
    @ObservedObject var store: StoreManager
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    @ObservedObject private var sfx = Sfx.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showRules = false

    var body: some View {
        let ui = theme.ui
        ZStack {
            ClothView(id: theme.cloth).ignoresSafeArea()
            if let v = game.view { GeometryReader { g in board(v, g.size) } }
            if let t = game.toast {
                Text(t).font(.subheadline.bold()).multilineTextAlignment(.center).foregroundStyle(ui.onAccent).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20).fill(ui.accent)).padding(.horizontal, 24).shadow(radius: 6).allowsHitTesting(false).transition(.opacity)
            }
            if let d = game.dialog { DialogView(d: d) { game.dialog = nil } }
        }
        .safeAreaInset(edge: .bottom) { if !store.isPremium { BannerAdView().frame(maxWidth: .infinity) } }
        .navigationTitle(k((game.view?.variant ?? game.options.variant).rawValue) + (game.role == .local ? " · " + levelName(game.options.level) : ""))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button { game.askLeave() } label: { Image(systemName: "chevron.backward") }.accessibilityLabel(k("menu")) }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { sfx.enabled.toggle() } label: { Image(systemName: sfx.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill") }.accessibilityLabel(k("sound"))
                Menu {
                    if game.role == .local { Button { game.restart() } label: { Label(k("newGame"), systemImage: "plus") } }
                    Button { showRules = true } label: { Label(k("rulesBtn"), systemImage: "book") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(k("menu"))
            }
        }
        .sheet(isPresented: $showRules) { RulesView().environment(\.layoutDirection, lang.direction).preferredColorScheme(.dark) }
        .onAppear { game.begin() }
        .onChange(of: game.leave) { if $0 { game.stop(); dismiss() } }
    }

    // MARK: Places on the table

    private struct Place {
        let size: CGSize, v: Seen
        var s: CGFloat { min(size.width / 400, size.height / 640, 1.7) }
        var top: CGFloat { 34 * s }                    // the score
        var seatsH: CGFloat { 84 * s }
        func seat(_ p: Int) -> CGPoint {
            if p == v.me { return CGPoint(x: size.width / 2, y: size.height) }
            let i = (p - v.me + v.n) % v.n - 1, room = min(size.width, CGFloat(v.n - 1) * 170 * s)
            return CGPoint(x: size.width / 2 + room * ((CGFloat(i) + 0.5) / CGFloat(v.n - 1) - 0.5), y: top + seatsH / 2 + 4)
        }
        // the hand: one row, or two when there are many tiles
        var perRow: Int { v.hand.count > 9 ? (v.hand.count + 1) / 2 : max(1, v.hand.count) }
        var unit: CGFloat { min((v.hand.count > 9 ? 27 : 36) * s, (size.width - 20) / CGFloat(perRow) - 6) }
        var handH: CGFloat { v.hand.count > 9 ? unit * 4 + 8 : unit * 2 }
        func hand(_ i: Int) -> CGPoint {
            let row = i / perRow, inRow = min(perRow, v.hand.count - row * perRow)
            return CGPoint(x: size.width / 2 + (CGFloat(i % perRow) - CGFloat(inRow - 1) / 2) * (unit + 6), y: size.height - 12 - handH + unit + CGFloat(row) * (unit * 2 + 8))
        }
        var line: CGFloat { size.height - 12 - max(72 * s, handH) - 22 * s }
        var actions: CGFloat { line - 34 * s }
        var status: CGFloat { actions - 36 * s }
        var field: CGRect { let y = top + seatsH + 12 * s; return CGRect(x: 6, y: y, width: size.width - 12, height: status - 16 * s - y) }
    }

    private struct Piece: Identifiable { let id: Int; let a, b: Int; var at: CGPoint; var unit: CGFloat; var flat = false; var glow: Color? = nil; var dim = false; var from: CGPoint; var z = 0.0; var hand = false }

    private struct Field {
        let tiles: [Placed], ghosts: [Placed]; var scale: CGFloat = 1, mid = CGPoint.zero, center = CGPoint.zero
        func at(_ p: Placed) -> CGPoint { CGPoint(x: center.x + (CGFloat(p.x + p.w / 2) - mid.x) * scale, y: center.y + (CGFloat(p.y + p.h / 2) - mid.y) * scale) }
    }

    /// The line of tiles, scaled to the free part of the table, with the places where the chosen tile can go.
    private func field(_ v: Seen, _ r: CGRect) -> Field {
        let tiles = Layout.place(v.first, v.spinner, v.arms)
        var ghosts: [Placed] = []
        if let id = game.sel {
            let t = Tile(id: id)
            for m in v.moves where m.id == id && m.arm >= 0 {
                let e = v.ends[m.arm], item = ArmItem(t: t, open: t.a == e ? t.b : t.a, touch: e)
                if let g = Layout.place(v.first, v.spinner, v.arms, extra: (m.arm, item)).first(where: { $0.ghost }) { ghosts.append(g) }
            }
        }
        var f = Field(tiles: tiles, ghosts: ghosts)
        let all = tiles + ghosts
        let x0 = min(-4.5, all.map { $0.x }.min() ?? 0), x1 = max(4.5, all.map { $0.x + $0.w }.max() ?? 0), y0 = min(-2.5, all.map { $0.y }.min() ?? 0), y1 = max(2.5, all.map { $0.y + $0.h }.max() ?? 0)
        f.scale = min(r.width / CGFloat(x1 - x0 + 0.4), r.height / CGFloat(y1 - y0 + 0.4))
        f.mid = CGPoint(x: (x0 + x1) / 2, y: (y0 + y1) / 2); f.center = CGPoint(x: r.midX, y: r.midY)
        return f
    }

    private func pieces(_ v: Seen, _ pl: Place, _ f: Field) -> [Piece] {
        let gold = Color(0xFFD76A), green = Color(0x7EE08A)
        var l = f.tiles.map { Piece(id: $0.id, a: $0.a, b: $0.b, at: f.at($0), unit: f.scale, flat: $0.w > $0.h, from: pl.seat(v.event?.p ?? v.me)) }
        let hand = v.hand.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
        for (i, t) in hand.enumerated() {
            let ok = v.playable(t.id)
            var at = pl.hand(i); if game.sel == t.id || game.hint?.id == t.id { at.y -= 12 }
            l.append(Piece(id: t.id, a: t.a, b: t.b, at: at, unit: pl.unit, glow: game.hint?.id == t.id ? green : game.sel == t.id ? .white : ok ? gold : nil, dim: v.canPlay && !ok, from: CGPoint(x: pl.size.width, y: pl.field.minY), z: 10, hand: true))
        }
        return l
    }

    private func board(_ v: Seen, _ size: CGSize) -> some View {
        let pl = Place(size: size, v: v), s = pl.s, f = field(v, pl.field)
        return ZStack {
            scores(v, s).frame(width: size.width - 20).position(x: size.width / 2, y: pl.top / 2 + 2)
            ForEach(1..<v.n, id: \.self) { i in
                let p = (v.me + i) % v.n
                seat(v, p, s).frame(width: min(size.width / CGFloat(v.n - 1) - 4, 150 * s)).position(pl.seat(p))
            }
            if v.variant.draws {
                Label("\(v.bone)", systemImage: "square.stack.3d.down.right.fill").font(.system(size: 13 * s, weight: .bold)).foregroundStyle(theme.ui.text)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(.black.opacity(0.35))).position(x: size.width - 38 * s, y: pl.field.minY + 8 * s)
                    .accessibilityLabel(k("bone") + ": \(v.bone)")
            }
            Text(game.status).font(.system(size: 14 * s, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                .frame(width: size.width - 24).position(x: size.width / 2, y: pl.status)
            actions(v, s).frame(width: size.width - 16).position(x: size.width / 2, y: pl.actions)
            myLine(v, s).position(x: size.width / 2, y: pl.line)
            ForEach(pieces(v, pl, f)) { c in
                TileView(a: c.a, b: c.b, unit: c.unit, flat: c.flat, glow: c.glow)
                    .opacity(c.dim ? 0.6 : 1)
                    .onTapGesture { if c.hand { game.tap(Tile(id: c.id)) } }
                    .accessibilityAddTraits(c.hand ? .isButton : [])
                    .position(c.at)
                    .zIndex(c.z)
                    .transition(.asymmetric(insertion: .modifier(active: Fly(by: CGSize(width: c.from.x - c.at.x, height: c.from.y - c.at.y), scale: 0.6, opacity: 0.2), identity: Fly(by: .zero, scale: 1, opacity: 1)), removal: .opacity))
            }
            ForEach(f.ghosts, id: \.arm) { g in
                Ghost(best: game.hint?.arm == g.arm).frame(width: CGFloat(g.w) * f.scale, height: CGFloat(g.h) * f.scale)
                    .contentShape(Rectangle().inset(by: -f.scale * 0.35))
                    .onTapGesture { game.tapEnd(g.arm) }
                    .accessibilityAddTraits(.isButton)
                    .position(f.at(g)).zIndex(20)
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: Parts

    private static let faces = ["🙂", "🧔", "👩", "👳"]

    /// Everybody's way to the target.
    private func scores(_ v: Seen, _ s: CGFloat) -> some View {
        HStack(spacing: 16) {
            ForEach(v.scores.indices, id: \.self) { i in
                VStack(spacing: 3 * s) {
                    HStack(spacing: 4) {
                        Text(game.slotName(i)).lineLimit(1).minimumScaleFactor(0.6)
                        Spacer(minLength: 0)
                        Text("\(v.scores[i])").monospacedDigit().foregroundStyle(theme.ui.accent)
                    }
                    .font(.system(size: 12 * s, weight: .bold)).foregroundStyle(theme.ui.text)
                    GeometryReader { g in
                        Capsule().fill(.black.opacity(0.35)).overlay(alignment: .leading) {
                            Capsule().fill(i == v.mySlot ? theme.ui.accent : theme.ui.muted).frame(width: g.size.width * min(1, CGFloat(v.scores[i]) / CGFloat(v.variant.target)))
                        }
                    }
                    .frame(height: 5 * s)
                }
            }
            Text("/ \(v.variant.target)" + (v.eggs > 0 ? " 🥚\(v.eggs)" : "")).font(.system(size: 11 * s)).foregroundStyle(theme.ui.muted)
        }
    }

    private func seat(_ v: Seen, _ p: Int, _ s: CGFloat) -> some View {
        let turn = v.turn == p && !v.roundOver, st = Theme.tiles(theme.tiles)
        return VStack(spacing: 3 * s) {
            HStack(spacing: 5) {
                Text(GameScreen.faces[p % 4]).font(.system(size: 22 * s))
                VStack(alignment: .leading, spacing: 0) {
                    Text(game.seatName(p)).font(.system(size: 12 * s, weight: .bold)).foregroundStyle(theme.ui.text).lineLimit(1).minimumScaleFactor(0.6)
                    if v.variant.teams { Text(k(v.slot(p) == v.mySlot ? "we" : "they")).font(.system(size: 10 * s, weight: .heavy)).foregroundStyle(v.slot(p) == v.mySlot ? theme.ui.accent : theme.ui.muted) }
                }
            }
            if let o = v.open {  // the round is over: everybody shows what is left
                HStack(spacing: 2) { ForEach(o[p].prefix(7), id: \.self) { TileView(a: $0.a, b: $0.b, unit: 13 * s) } }.frame(height: 26 * s)
            } else {
                HStack(spacing: 2) {
                    ForEach(0..<min(10, v.counts[p]), id: \.self) { _ in RoundedRectangle(cornerRadius: 2).fill(st.face).overlay(RoundedRectangle(cornerRadius: 2).stroke(.black.opacity(0.35), lineWidth: 0.7)).frame(width: 8 * s, height: 16 * s) }
                    Text("\(v.counts[p])").font(.system(size: 11 * s, weight: .bold)).foregroundStyle(theme.ui.muted).padding(.leading, 3)
                }
                .frame(height: 26 * s)
            }
        }
        .padding(.vertical, 4 * s)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(turn ? Color(0xFFD76A).opacity(0.2) : .black.opacity(0.12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(0xFFD76A).opacity(turn ? 0.7 : 0), lineWidth: 2)))
        .overlay { if let b = game.bubbles[p] { speech(b, s) } }
    }
    private func speech(_ t: String, _ s: CGFloat) -> some View {
        Text(t).font(.system(size: 14 * s, weight: .bold)).foregroundStyle(Color(0x222222)).lineLimit(1).fixedSize().padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(t.hasPrefix("+") ? Color(0xFFD76A) : .white)).shadow(radius: 3)
    }
    private func pill(_ t: String, _ s: CGFloat, _ primary: Bool = true, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(t).font(.system(size: 15 * s, weight: .heavy)).foregroundStyle(Color(0x22170A)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 18 * s).frame(minHeight: 36 * s)
                .background(RoundedRectangle(cornerRadius: 10).fill(primary ? theme.ui.accent : Color(0xF3EEE2)))
        }
    }
    private func actions(_ v: Seen, _ s: CGFloat) -> some View {
        HStack(spacing: 8) {
            if v.myTurn && v.kind == .draw { pill("+ " + k("drawBtn"), s) { game.draw() } }
            if v.myTurn && v.kind == .pass { pill(k("pass"), s) { game.pass() } }
            if game.role == .local && v.canPlay { pill("💡", s, false) { game.askHint() }.overlay { if game.thinking { ProgressView().tint(.black) } }.accessibilityLabel(k("hint")) }
        }
    }
    private func myLine(_ v: Seen, _ s: CGFloat) -> some View {
        Text(GameScreen.faces[0] + " " + k("you") + " · \(v.counts[v.me])").font(.system(size: 12 * s, weight: v.myTurn ? .bold : .regular)).foregroundStyle(v.myTurn ? Color(0xFFD76A) : theme.ui.muted)
            .overlay { if let b = game.bubbles[v.me] { speech(b, s) } }
    }
}

/// A place for the chosen tile, it breathes.
private struct Ghost: View {
    let best: Bool
    @State private var on = false
    var body: some View {
        let c = best ? Color(0x7EE08A) : Color(0xFFD76A)
        RoundedRectangle(cornerRadius: 5).fill(c.opacity(on ? 0.45 : 0.15)).overlay(RoundedRectangle(cornerRadius: 5).stroke(c.opacity(on ? 1 : 0.6), lineWidth: 2)).padding(1)
            .onAppear { withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { on = true } }
    }
}

struct DialogView: View {
    let d: Dialog
    let close: () -> Void
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let ui = theme.ui
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 13) {
                if let x = d.icon { Text(x).font(.system(size: 46)) }
                if let x = d.title { Text(x).font(.title2.bold()).foregroundStyle(ui.accent) }
                if let x = d.body { Text(x) }
                if let x = d.sub { Text(x).font(.subheadline).foregroundStyle(ui.muted) }
                if let s = d.share {
                    ShareLink(item: s) { Label(k("share"), systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13).background(RoundedRectangle(cornerRadius: 14).fill(ui.bg2)) }
                }
                ForEach(d.buttons) { b in
                    Button { close(); b.run() } label: {
                        Text(b.label).font(.headline).foregroundStyle(b.primary ? ui.onAccent : ui.text).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 14).fill(b.primary ? ui.accent : ui.bg2))
                    }
                }
            }
            .foregroundStyle(ui.text)
            .multilineTextAlignment(.center)
            .padding(22)
            .background(RoundedRectangle(cornerRadius: 22).fill(ui.panel).overlay(RoundedRectangle(cornerRadius: 22).stroke(ui.accent.opacity(0.5), lineWidth: 1)))
            .frame(maxWidth: 380)
            .padding(24)
        }
    }
}
