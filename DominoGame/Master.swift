import Foundation

/// The «Master» bot. It never looks at hidden tiles: it counts what has been played and remembers which numbers a player did not
/// have when he passed or drew. Then it imagines many possible deals of the hidden tiles and plays each candidate move to the end
/// of the round in all of them. The same algorithm as in the Android game. Inside: a hand is a bit mask over the 28 tiles.
struct Master {
    // two declarations: with both closures in one the compiler gave B the values of A
    private static let A = Tile.all.map { $0.a }
    private static let B = Tile.all.map { $0.b }
    private static let index: [Int] = { var x = [Int](repeating: 0, count: 49); for (i, t) in Tile.all.enumerated() { x[t.id] = i }; return x }()
    private static let suits: [Int] = (0...6).map { v in Tile.all.enumerated().reduce(0) { $0 | ($1.element.a == v || $1.element.b == v ? 1 << $1.offset : 0) } }

    private let A = Master.A, B = Master.B, SUIT = Master.suits
    private struct Rnd { var x: UInt64; mutating func next(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int((x >> 20) % UInt64(n)) } }
    private var rnd = Rnd(x: UInt64.random(in: 1...UInt64.max))
    private var n = 2, teams = false, draws = false, fives = false, target = 0
    private var hands = [0, 0, 0, 0]
    private var bone = [Int](repeating: 0, count: 28), bn = 0
    private var ends = [0, 0, 0, 0], dbl = [false, false, false, false], len = [0, 0, 0, 0]
    private var started = false, spin = false, firstA = 0, firstB = 0
    private var turn = 0, passes = 0
    private var gain = [0, 0, 0, 0], before = [0, 0, 0, 0]
    private var over = false, winner = -1

    private func sum() -> Int {
        if spin {
            if len[0] == 0 && len[1] == 0 { return 2 * firstA }
            var s = 0
            for a in 0..<4 where len[a] > 0 { s += dbl[a] ? 2 * ends[a] : ends[a] }
            return len[0] == 0 || len[1] == 0 ? s + 2 * firstA : s
        }
        if len[0] == 0 && len[1] == 0 { return firstA + firstB }
        return (dbl[0] ? 2 * ends[0] : ends[0]) + (dbl[1] ? 2 * ends[1] : ends[1])
    }

    private mutating func place(_ t: Int, _ arm: Int) {
        let d = A[t] == B[t]
        if !started {
            started = true; firstA = A[t]; firstB = B[t]; spin = fives && d
            ends[0] = A[t]; ends[1] = B[t]; ends[2] = A[t]; ends[3] = A[t]; dbl[0] = d; dbl[1] = d; dbl[2] = false; dbl[3] = false
        } else { ends[arm] = A[t] == ends[arm] ? B[t] : A[t]; dbl[arm] = d; len[arm] += 1 }
    }
    private var armCount: Int { !started ? 0 : spin && len[0] > 0 && len[1] > 0 ? 4 : 2 }

    private mutating func play(_ p: Int, _ t: Int, _ arm: Int) {
        hands[p] &= ~(1 << t)
        place(t, arm)
        if fives { let s = sum(); if s > 0 && s % 5 == 0 { gain[p] += s } }
        passes = 0
        if hands[p] == 0 { over = true; winner = p; return }
        if fives && before[p] + gain[p] >= target { over = true; winner = -2; return }
        turn = (p + 1) % n
    }

    private mutating func playOut() {
        while !over {
            let p = turn, c = armCount
            var m = 0
            for a in 0..<c { m |= hands[p] & SUIT[ends[a]] }
            if m == 0 {
                if draws && bn > 0 { bn -= 1; hands[p] |= 1 << bone[bn]; continue }
                passes += 1
                if passes >= n { over = true; winner = -1; return }
                turn = (p + 1) % n; continue
            }
            var bt = -1, ba = 0, bv = -1
            while m != 0 {
                let t = m.trailingZeroBitCount; m &= m - 1
                for a in 0..<c {
                    let e = ends[a]
                    if A[t] != e && B[t] != e { continue }
                    let o = A[t] == e ? B[t] : A[t]
                    var v = (A[t] + B[t] + (A[t] == B[t] ? 4 : 0) + 2 * (hands[p] & SUIT[o]).nonzeroBitCount) * 4 + rnd.next(14)
                    if fives {
                        let od = dbl[a]; ends[a] = o; dbl[a] = A[t] == B[t]; len[a] += 1
                        let s = sum(); len[a] -= 1; ends[a] = e; dbl[a] = od
                        if s > 0 && s % 5 == 0 { v += 12 * s }
                    }
                    if v > bv { bv = v; bt = t; ba = a }
                }
            }
            play(p, bt, ba)
        }
    }

    private func pips(_ m: Int) -> Int { var x = m, s = 0; while x != 0 { let t = x.trailingZeroBitCount; x &= x - 1; s += A[t] + B[t] }; return s }

    /// Points of this round for seat `me` minus the points of the best opponent.
    private mutating func score(_ me: Int, _ eggs: Int) -> Double {
        if teams {
            let a = pips(hands[0]) + pips(hands[2]), b = pips(hands[1]) + pips(hands[3])
            let to: Int, pts: Int
            if winner >= 0 { to = 1 - winner % 2; pts = (to == 0 ? a : b) + eggs }
            else { if a == b { return 0 }; to = a > b ? 0 : 1; pts = a + b + eggs }
            return to == me % 2 ? -Double(pts) : Double(pts)
        }
        if winner != -2 {
            let h = (0..<n).map { pips(hands[$0]) }
            var w = winner
            if w < 0 { let mn = h.min()!; w = h.filter { $0 == mn }.count == 1 ? h.firstIndex(of: mn)! : -1 }
            if w >= 0 { var s = h.reduce(0, +) - h[w]; if fives { s = Int((Double(s) / 5).rounded()) * 5 }; gain[w] += s }
        }
        var best = -1000, all = 0
        for j in 0..<n where j != me { best = max(best, gain[j]); all += gain[j] }
        return Double(gain[me]) - (Double(best) + Double(all) / Double(n - 1)) / 2
    }

    private struct Option { let mv: Move; var sum = 0.0, sq = 0.0, cnt = 0.0, on = true; var rate: Double { sum / cnt } }

    mutating func choose(_ m: Match, _ p: Int, _ seconds: Double) -> Move {
        var opts = m.moves(p).map { Option(mv: $0) }
        if opts.count == 1 { return opts[0].mv }
        n = m.n; teams = m.variant.teams; draws = m.variant.draws; fives = m.variant.fives5; target = m.variant.target
        let index = Master.index, sizes = m.hands.map { $0.count }
        let own = m.hands[p].reduce(0) { $0 | 1 << index[$1.id] }
        var known = own
        if let f = m.first { known |= 1 << index[f.id] }
        for a in m.arms { for x in a { known |= 1 << index[x.t.id] } }
        var free = (0..<28).filter { (known >> $0) & 1 == 0 }
        // the seats with the fewest possible tiles are dealt first
        let allowed = (0..<n).map { j in free.reduce(0) { (m.lack[j] >> A[$1]) & 1 == 0 && (m.lack[j] >> B[$1]) & 1 == 0 ? $0 | 1 << $1 : $0 } }
        let order = (0..<n).filter { $0 != p }.sorted { allowed[$0].nonzeroBitCount - sizes[$0] < allowed[$1].nonzeroBitCount - sizes[$1] }
        var deal = [0, 0, 0, 0]
        let until = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1e9)
        var worlds = 0
        while worlds < 20000 && (worlds < 24 || DispatchTime.now().uptimeNanoseconds < until) {
            var used = 0, tries = 0
            while true {
                for i in stride(from: free.count - 1, to: 0, by: -1) { free.swapAt(i, rnd.next(i + 1)) }
                used = 0
                var ok = true
                for j in order {
                    var h = 0, c = sizes[j]
                    for t in free where c > 0 { let b = 1 << t; if used & b == 0 && (allowed[j] & b != 0 || tries >= 40) { h |= b; used |= b; c -= 1 } }
                    if c > 0 { ok = false; break }
                    deal[j] = h
                }
                if ok { break }
                tries += 1
            }
            for x in opts.indices where opts[x].on {
                for j in 0..<n { hands[j] = j == p ? own : deal[j]; gain[j] = 0; before[j] = teams ? 0 : m.scores[j] }
                bn = 0
                for t in free where used & (1 << t) == 0 { bone[bn] = t; bn += 1 }
                started = m.first != nil; spin = m.spinner
                if let f = m.first { firstA = f.a; firstB = f.b }
                for a in 0..<4 { ends[a] = m.ends[a]; dbl[a] = m.endDouble[a]; len[a] = m.arms[a].count }
                passes = m.passes; over = false; winner = -1; turn = p
                play(p, index[opts[x].mv.id], max(0, opts[x].mv.arm))
                playOut()
                let s = score(p, m.eggs)
                opts[x].sum += s; opts[x].sq += s * s; opts[x].cnt += 1
            }
            worlds += 1
            if worlds & 63 == 0 {
                let best = opts.indices.filter { opts[$0].on }.max { opts[$0].rate < opts[$1].rate }!
                let b = opts[best].rate, vb = opts[best].sq / opts[best].cnt - b * b
                for x in opts.indices where opts[x].on && x != best {
                    let a = opts[x].rate, v = (opts[x].sq / opts[x].cnt - a * a + vb) / Double(worlds)
                    if a < b - 2.5 * v.squareRoot() { opts[x].on = false }
                }
                if opts.filter({ $0.on }).count == 1 { break }
            }
        }
        return opts.filter { $0.on }.max { $0.rate < $1.rate }!.mv
    }
}
