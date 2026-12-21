import Foundation

/// Geometry for the disposition views: alliance groups, a matrix order, and a distance layout.
public extension Scenario {

    /// A player's label in charts and tables. Charts group rows by label, so a short name two players share
    /// becomes the full name (or the name and id).
    func label(_ f: Int) -> String {
        let short = factions[f].shortName
        if factions.filter({ $0.shortName == short }).count == 1 { return short }
        return factions.filter({ $0.name == factions[f].name }).count == 1 ? factions[f].name : "\(factions[f].name) (\(factions[f].id))"
    }

    /// The same board with every pair Competitors: classic play, for seeing what dispositions change.
    var withoutDispositions: Scenario { var s = self; s.relations = []; return s }

    /// The same board with every player Mixed and Limited and no edge: dice as in classic play.
    var withoutStrategies: Scenario {
        var s = self
        for i in s.factions.indices { s.factions[i].weights = .mixed; s.factions[i].regulation = .limited }
        s.strategyEdge = 0
        return s
    }

    /// Whether any player's strategy changes its dice.
    var hasStrategies: Bool { strategyEdge > 0 && factions.contains { $0.attackPoints + $0.defensePoints > 0 } }

    /// Players joined by chains of Allies ties, in player order. Players with no ally are groups of one.
    func alliances() -> [[String]] {
        // Duplicate ids are a validation error; count each once so an invalid board still draws.
        var seen = Set<String>()
        let ids = factions.map(\.id).filter { seen.insert($0).inserted }
        var group = Dictionary(ids.map { ($0, $0) }, uniquingKeysWith: { a, _ in a })
        func root(_ x: String) -> String { var x = x; while let p = group[x], p != x { x = p }; return x }
        for r in relations where r.disposition == .allies && group[r.a] != nil && group[r.b] != nil {
            let (a, b) = (root(r.a), root(r.b))
            if a != b { group[max(a, b)] = min(a, b) }
        }
        var order: [String] = [], members: [String: [String]] = [:]
        for id in ids {
            let r = root(id)
            if members[r] == nil { order.append(r) }
            members[r, default: []].append(id)
        }
        return order.map { members[$0]! }
    }

    /// Player order for the matrix: allies side by side, then everyone else, neutrals last.
    func dispositionOrder() -> [String] {
        let neutral = Set(factions.filter(\.isNeutral).map(\.id))
        let groups = alliances().sorted { ($0.count > 1 ? 0 : 1) < ($1.count > 1 ? 0 : 1) }  // stable: keeps player order
        let all = groups.flatMap { $0 }
        return all.filter { !neutral.contains($0) } + all.filter { neutral.contains($0) }
    }

    /// One point per player (in `factions` order) where distance follows disposition:
    /// allies closest, then partners, competitors, and enemies furthest. The long axis runs 0...1 horizontally;
    /// the other starts at 0. The same every time.
    func dispositionLayout() -> [(x: Double, y: Double)] {
        let n = factions.count
        guard n > 1 else { return Array(repeating: (0.5, 0.5), count: n) }
        let target: [Disposition: Double] = [.allies: 1, .partners: 2.6, .competitors: 4.2, .enemies: 6]
        let b = Board(self)
        var p = (0..<n).map { i -> (Double, Double) in
            let a = Double(i) / Double(n) * 2 * .pi
            return (cos(a) * 3, sin(a) * 3)
        }
        // Stress majorization (SMACOF, one point at a time), weighted 1/d² so near ties matter most.
        for _ in 0..<400 {
            for i in 0..<n {
                var sx = 0.0, sy = 0.0, sw = 0.0
                for j in 0..<n where j != i {
                    let d = target[b.dispositions[i][j]]!, w = 1 / (d * d)
                    let dx = p[i].0 - p[j].0, dy = p[i].1 - p[j].1
                    let len = max(hypot(dx, dy), 1e-6)
                    sx += w * (p[j].0 + d * dx / len); sy += w * (p[j].1 + d * dy / len); sw += w
                }
                p[i] = (sx / sw, sy / sw)
            }
        }
        // Turn the long axis horizontal so the layout fills a wide card.
        let mx = p.map(\.0).reduce(0, +) / Double(n), my = p.map(\.1).reduce(0, +) / Double(n)
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for q in p { let dx = q.0 - mx, dy = q.1 - my; sxx += dx * dx; syy += dy * dy; sxy += dx * dy }
        let t = -0.5 * atan2(2 * sxy, sxx - syy)
        p = p.map { q in let dx = q.0 - mx, dy = q.1 - my; return (dx * cos(t) - dy * sin(t), dx * sin(t) + dy * cos(t)) }
        if (p.map(\.1).max()! - p.map(\.1).min()!) > (p.map(\.0).max()! - p.map(\.0).min()!) { p = p.map { ($0.1, -$0.0) } }
        let xs = p.map(\.0), ys = p.map(\.1)
        let (x0, y0) = (xs.min()!, ys.min()!)
        let span = max(xs.max()! - x0, ys.max()! - y0, 1e-6)
        return p.map { (($0.0 - x0) / span, ($0.1 - y0) / span) }
    }
}
