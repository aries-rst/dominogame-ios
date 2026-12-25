import SwiftUI

extension Color {
    init(_ hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

struct Palette { let bg, bg2, panel, text, muted, accent, danger: Color; var onAccent = Color(0x1D140A) }
struct Cloth { let c1, c2: Color; let ui: Palette; var pattern = false }
/// Face, rim, the line in the middle and the pips; colored: each number has its own colour.
struct TileStyle { let face, rim, line, pip: Color; var colored = false }

/// The chosen table, tiles and speed.
final class Theme: ObservableObject {
    static let shared = Theme()
    static let cloths = ["wood", "felt", "suzani", "samarkand"], tileSets = ["ivory", "ebony", "color"]
    private let d = UserDefaults.standard
    @Published var cloth: String { didSet { if !Shots.active { d.set(cloth, forKey: "cloth") } } }
    @Published var tiles: String { didSet { if !Shots.active { d.set(tiles, forKey: "tiles") } } }
    @Published var fast: Bool { didSet { d.set(fast, forKey: "fastBots") } }
    var ui: Palette { Theme.of(cloth).ui }
    private init() { cloth = d.string(forKey: "cloth") ?? "wood"; tiles = d.string(forKey: "tiles") ?? "ivory"; fast = d.bool(forKey: "fastBots") }

    static func of(_ id: String) -> Cloth {
        switch id {
        case "wood": return Cloth(c1: Color(0x8A5A2E), c2: Color(0x5C3A1C), ui: Palette(bg: Color(0x22150C), bg2: Color(0x45301C), panel: Color(0x33200F), text: Color(0xFBEFD9), muted: Color(0xD8C2A0), accent: Color(0xE8A94B), danger: Color(0xFF7A66)))
        case "suzani": return Cloth(c1: Color(0x8E2430), c2: Color(0x5E1520), ui: Palette(bg: Color(0x2A0D12), bg2: Color(0x4F1A24), panel: Color(0x3A1219), text: Color(0xFBEEE0), muted: Color(0xE0BFB0), accent: Color(0xE8B24A), danger: Color(0xFF8A6A)), pattern: true)
        case "samarkand": return Cloth(c1: Color(0x1D4F8A), c2: Color(0x12305A), ui: Palette(bg: Color(0x0A1A33), bg2: Color(0x1A3A66), panel: Color(0x12284A), text: Color(0xF2ECDC), muted: Color(0xA9BDD6), accent: Color(0xE3B04B), danger: Color(0xFF7A66)), pattern: true)
        default: return Cloth(c1: Color(0x1F6B45), c2: Color(0x14512F), ui: Palette(bg: Color(0x10241A), bg2: Color(0x21452F), panel: Color(0x183626), text: Color(0xF4EFE2), muted: Color(0xB9C7B8), accent: Color(0xE0B04F), danger: Color(0xFF7A66)))
        }
    }
    static func tiles(_ id: String) -> TileStyle {
        switch id {
        case "ebony": return TileStyle(face: Color(0x24211F), rim: Color(0x0F0E0D), line: Color(0x77705F), pip: Color(0xF6F1E4))
        case "color": return TileStyle(face: Color(0xFBF6EA), rim: Color(0xE6DCC4), line: Color(0x8F846D), pip: Color(0x1B1B1B), colored: true)
        default: return TileStyle(face: Color(0xFBF6EA), rim: Color(0xE6DCC4), line: Color(0x8F846D), pip: Color(0x1B1B1B))
        }
    }
}

/// The table: cloth with light in the middle; the national themes have rosettes or eight-pointed stars woven in.
struct ClothView: View {
    let id: String
    var body: some View {
        let c = Theme.of(id)
        ZStack {
            GeometryReader { g in RadialGradient(colors: [c.c1, c.c2], center: .center, startRadius: 0, endRadius: max(g.size.width, g.size.height) * 0.62) }
            if c.pattern || id == "wood" {
                Canvas { ctx, s in
                    if id == "wood" {
                        var y: CGFloat = 0, i = 0
                        while y < s.height {
                            var p = Path(); p.move(to: CGPoint(x: 0, y: y))
                            p.addCurve(to: CGPoint(x: s.width, y: y + CGFloat(i % 3) * 5), control1: CGPoint(x: s.width * 0.3, y: y + CGFloat(i * 7 % 11) - 5), control2: CGPoint(x: s.width * 0.7, y: y - CGFloat(i * 5 % 9) + 4))
                            ctx.stroke(p, with: .color(.black.opacity(i % 6 == 0 ? 0.22 : 0.07)), lineWidth: i % 6 == 0 ? 1.5 : 1)
                            y += 13; i += 1
                        }
                        return
                    }
                    let step: CGFloat = 86, line = GraphicsContext.Shading.color(c.ui.accent.opacity(0.16))
                    var y = step / 2, row = 0
                    while y < s.height + step {
                        var x = row % 2 == 0 ? step / 2 : 0
                        while x < s.width + step {
                            let o = CGPoint(x: x, y: y)
                            if id == "samarkand" {
                                for a in [0.0, Double.pi / 4] {
                                    var p = Path()
                                    for q in 0..<4 { let t = a + Double(q) * .pi / 2; let v = CGPoint(x: o.x + 26 * cos(t), y: o.y + 26 * sin(t)); if q == 0 { p.move(to: v) } else { p.addLine(to: v) } }
                                    p.closeSubpath(); ctx.stroke(p, with: line, lineWidth: 1.5)
                                }
                            } else {
                                for q in 0..<8 { let t = Double(q) * .pi / 4; ctx.stroke(Path(ellipseIn: CGRect(x: o.x + 19 * cos(t) - 6, y: o.y + 19 * sin(t) - 6, width: 12, height: 12)), with: line, lineWidth: 1.5) }
                                ctx.stroke(Path(ellipseIn: CGRect(x: o.x - 10, y: o.y - 10, width: 20, height: 20)), with: line, lineWidth: 1.5)
                                ctx.stroke(Path(ellipseIn: CGRect(x: o.x - 30, y: o.y - 30, width: 60, height: 60)), with: line, lineWidth: 1)
                            }
                            x += step
                        }
                        y += step * 0.87; row += 1
                    }
                }
            }
        }
    }
}

/// One tile; a is the left or the top number.
struct TileView: View {
    let a: Int, b: Int
    let unit: CGFloat
    var flat = false
    var glow: Color? = nil
    var set: String? = nil
    @ObservedObject private var theme = Theme.shared
    private static let pips: [[(CGFloat, CGFloat)]] = [
        [], [(0.5, 0.5)], [(0.27, 0.27), (0.73, 0.73)], [(0.27, 0.27), (0.5, 0.5), (0.73, 0.73)], [(0.27, 0.27), (0.73, 0.27), (0.27, 0.73), (0.73, 0.73)],
        [(0.27, 0.27), (0.73, 0.27), (0.5, 0.5), (0.27, 0.73), (0.73, 0.73)], [(0.27, 0.24), (0.27, 0.5), (0.27, 0.76), (0.73, 0.24), (0.73, 0.5), (0.73, 0.76)]
    ]
    private static let colors: [UInt32] = [0, 0xC0392B, 0x1F7A3F, 0xD0701B, 0x1E4FA3, 0x7A3FA3, 0x0E7C86]
    var body: some View {
        let st = Theme.tiles(set ?? theme.tiles)
        Canvas { ctx, s in
            let u = flat ? s.height : s.width, r = CGRect(origin: .zero, size: s).insetBy(dx: u * 0.03, dy: u * 0.03), p = Path(roundedRect: r, cornerRadius: u * 0.15)
            ctx.fill(p, with: .color(st.rim))
            ctx.fill(Path(roundedRect: r.insetBy(dx: u * 0.035, dy: u * 0.035), cornerRadius: u * 0.12), with: .linearGradient(Gradient(colors: [st.face, st.face.opacity(0.93)]), startPoint: .zero, endPoint: CGPoint(x: s.width, y: s.height)))
            var l = Path()
            if flat { l.move(to: CGPoint(x: u, y: u * 0.18)); l.addLine(to: CGPoint(x: u, y: u * 0.82)) } else { l.move(to: CGPoint(x: u * 0.18, y: u)); l.addLine(to: CGPoint(x: u * 0.82, y: u)) }
            ctx.stroke(l, with: .color(st.line), lineWidth: max(0.8, u * 0.035))
            ctx.fill(Path(ellipseIn: CGRect(x: s.width / 2 - u * 0.055, y: s.height / 2 - u * 0.055, width: u * 0.11, height: u * 0.11)), with: .color(st.line))
            for (n, v) in [a, b].enumerated() {
                let o = CGPoint(x: flat ? CGFloat(n) * u : 0, y: flat ? 0 : CGFloat(n) * u), c = st.colored ? Color(TileView.colors[v]) : st.pip
                for q in TileView.pips[v] {
                    let x = o.x + (flat ? q.1 : q.0) * u, y = o.y + (flat ? q.0 : q.1) * u, d = u * 0.18
                    ctx.fill(Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)), with: .color(c))
                }
            }
            if let g = glow { ctx.stroke(p, with: .color(g), lineWidth: max(2, u * 0.09)) }
        }
        .frame(width: flat ? unit * 2 : unit, height: flat ? unit : unit * 2)
        .shadow(color: .black.opacity(0.4), radius: unit * 0.05, y: unit * 0.05)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel("\(a) \(b)")
    }
}

func tileName(_ t: Tile) -> String { "[\(t.a)|\(t.b)]" }
