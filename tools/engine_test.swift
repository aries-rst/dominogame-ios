import Foundation
func check(_ ok: Bool, _ what: String = "", _ line: Int = #line) { if !ok { print("FAILED", what, "line", line); exit(1) } }
// Rules and bots without the screens: swiftc -O Engine.swift Master.swift Layout.swift main.swift
func match(_ v: Variant, _ n: Int, _ me: Int, _ lv: Int, _ other: Int) -> Bool {
    let m = Match(v, players: n); var steps = 0
    m.newRound()
    while !m.over {
        guard let w = m.pending else { m.newRound(); continue }
        let mine = v.teams ? w.p % 2 == me % 2 : w.p == me
        guard let a = m.botAct(mine ? lv : other, seconds: 0.006), m.legal(w.p, a) else { fatalError("illegal move") }
        m.make(w.p, a)
        let all = m.hands.flatMap { $0 } + m.bone + (m.first.map { [$0] } ?? []) + m.arms.flatMap { $0.map { $0.t } }
        check(all.count == 28 && Set(all).count == 28, "tiles lost")
        for arm in m.arms { for (x, y) in zip(arm, arm.dropFirst()) { check(x.open == y.touch) } }
        let l = Layout.place(m.first, m.spinner, m.arms)
        check(l.count == 1 + m.arms.reduce(0) { $0 + $1.count } || m.first == nil)
        for i in l.indices { for j in l.indices where j > i { let a = l[i], b = l[j]; check(a.x + a.w <= b.x + 0.01 || b.x + b.w <= a.x + 0.01 || a.y + a.h <= b.y + 0.01 || b.y + b.h <= a.y + 0.01 || v == .fives, "tiles overlap \(l[i]) \(l[j]) \(l.map { "\($0.a)\($0.b)@\($0.x),\($0.y)" })") } }
        let s = Seen(m, me: 0, names: [], game: 0, seq: 0)
        let back = try! JSONDecoder().decode(Seen.self, from: JSONEncoder().encode(s))
        check(back.hand == s.hand && back.moves == s.moves && back.arms == s.arms)
        steps += 1; check(steps < 20000)
    }
    return m.winner == m.slot(me)
}
for (v, n) in [(Variant.kozel, 4), (.block, 2), (.draw, 3), (.fives, 2)] {
    var a = 0, b = 0; let games = 60
    for g in 0..<games { if match(v, n, g % n, 2, 0) { a += 1 }; if match(v, n, g % n, 3, 2) { b += 1 } }
    print(v, n, "hard against easy won", a, "master against hard", b, "of", games, "equal", v.teams ? games / 2 : games / n)
}
