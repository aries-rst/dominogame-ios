import Foundation

/// A tile placed on the table, in half-tile units: (x, y) top left, 2×1 or 1×2; a = left or top number.
struct Placed: Equatable, Identifiable {
    let id: Int
    var x, y, w, h: Double
    var a, b: Int
    var arm: Int
    var ghost = false
}

/// Turns the line into rectangles, the same way as in the Android game. Each arm has its own frame (u along, v the side it turns to):
/// without a spinner the right arm turns down and the left arm up, in full rows; with a spinner every arm zigzags in its quarter.
enum Layout {
    private struct Loc { let u, v: Double; let along: Bool; let neg, pos: Int }
    // arm -> (the u axis is x, the sign of u, the v axis is x, the sign of v)
    private static let map: [(ux: Bool, us: Double, vx: Bool, vs: Double)] = [(true, -1, false, -1), (true, 1, false, 1), (false, -1, true, 1), (false, 1, true, -1)]

    private static func arm(_ list: [ArmItem], _ s: Double, _ lo: Double, _ hi: Double) -> [Loc] {
        var out: [Loc] = [], u = s, row = 0.0, dir = 1.0, lastDouble = false
        for i in list {
            let near = i.touch, far = i.open, dbl = near == far, len = dbl ? 1.0 : 2.0
            if dir > 0 ? u + len <= hi : u - len >= lo {
                if dbl { out.append(Loc(u: u + dir * 0.5, v: row, along: false, neg: near, pos: far)) }
                else { out.append(Loc(u: u + dir, v: row, along: true, neg: dir > 0 ? near : far, pos: dir > 0 ? far : near)) }
                u += len * dir; lastDouble = dbl
            } else {
                let top = row + (lastDouble ? 1 : 0.5)
                out.append(Loc(u: u - dir * 0.5, v: top + 1, along: false, neg: near, pos: far))
                row = top + 1.5; u -= dir; dir = -dir; lastDouble = false
            }
        }
        return out
    }

    /// `extra` is a tile that is not played yet, to show where it would go.
    static func place(_ first: Tile?, _ spinner: Bool, _ arms: [[ArmItem]], extra: (arm: Int, item: ArmItem)? = nil) -> [Placed] {
        guard let f = first else { return [] }
        var res = [f.double ? Placed(id: f.id, x: -0.5, y: -1, w: 1, h: 2, a: f.a, b: f.b, arm: -1) : Placed(id: f.id, x: -1, y: -0.5, w: 2, h: 1, a: f.a, b: f.b, arm: -1)]
        let s = f.double ? 0.5 : 1
        let cfg: [(Double, Double, Double)] = spinner ? [(0.5, 1.5, 6), (0.5, 1.5, 6), (1, 1.5, 5), (1, 1.5, 5)] : [(s, -5, 5), (s, -5, 5)]
        for (i, c) in cfg.enumerated() {
            var list = arms[i]
            let more = extra?.arm == i
            if more, let e = extra { list.append(e.item) }
            let m = map[i]
            for (k, p) in arm(list, c.0, c.1, c.2).enumerated() {
                var x = 0.0, y = 0.0
                if m.ux { x += m.us * p.u } else { y += m.us * p.u }
                if m.vx { x += m.vs * p.v } else { y += m.vs * p.v }
                let horiz = p.along ? m.ux : m.vx, neg = (p.along ? m.us : m.vs) < 0
                let w = horiz ? 2.0 : 1.0, h = horiz ? 1.0 : 2.0
                res.append(Placed(id: list[k].t.id, x: x - w / 2, y: y - h / 2, w: w, h: h, a: neg ? p.pos : p.neg, b: neg ? p.neg : p.pos, arm: i, ghost: more && k == list.count - 1))
            }
        }
        return res
    }
}
