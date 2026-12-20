import Foundation

/// A heuristic computer player. `step` makes one move so the UI can animate it;
/// `playTurn` loops it for simulations.
public enum ComputerPlayer {

    /// Plays the rest of the current player's turn.
    public static func playTurn(_ g: inout GameState) {
        var steps = 0
        while steps < 5000, step(&g) { steps += 1 }
    }

    /// Makes one move. Returns false when it ends the turn (or the game is over).
    @discardableResult
    public static func step(_ g: inout GameState) -> Bool {
        do {
            switch g.phase {
            case .over:
                return false
            case .reinforce:
                if let set = g.tradeOptions().first, g.mustTrade || g.player.cards.count >= 4 || g.reinforcements == 0 {
                    try g.trade(set)
                } else {
                    try g.place(bestPlacement(g), g.reinforcements)
                }
                return true
            case .attack:
                if let (from, to) = bestAttack(g) {
                    try g.attack(from: from, to: to, dice: min(3, g.armies[from] - 1))
                } else {
                    try g.endAttack()
                }
                return true
            case let .occupy(from, _, minimum):
                let left = g.armies[from] - 1
                let keep = threatened(g, from) ? left / 2 : 0
                try g.occupy(max(minimum, left - keep))
                return true
            case .fortify:
                if let (from, to, n) = bestFortify(g) { try g.fortify(from: from, to: to, count: n) } else { try g.endTurn() }
                return false
            }
        } catch {
            // A heuristic should never pick an illegal move; if it does, end the turn rather than loop.
            if g.phase == .attack || g.phase == .fortify { try? g.endTurn() }
            return false
        }
    }

    // MARK: Heuristics

    static func enemyNeighbours(_ g: GameState, _ t: Int) -> [Int] { g.board.adjacency[t].filter { g.owner[$0] != g.owner[t] } }
    static func threatened(_ g: GameState, _ t: Int) -> Bool { !enemyNeighbours(g, t).isEmpty }

    /// How much the player wants a territory: finishing a continent, breaking someone else's.
    static func value(_ g: GameState, _ t: Int, for f: Int) -> Double {
        let c = g.board.continentOf[t]
        let m = g.board.members[c]
        let mine = Double(m.filter { g.owner[$0] == f }.count) / Double(max(1, m.count))
        let bonus = Double(g.scenario.continents[c].bonus)
        let breaks = g.ownsContinent(c, g.owner[t]) ? bonus : 0
        // Finishing off a rival wins its cards; neutrals hold no cards and never need beating.
        let weakVictim = !g.scenario.factions[g.owner[t]].isNeutral && g.held(by: g.owner[t]) <= 2 ? 3.0 : 0
        return 1 + mine * mine * bonus + breaks + weakVictim
    }

    static func bestPlacement(_ g: GameState) -> Int {
        let f = g.faction
        var rng = noise(g)
        var best = g.owner.firstIndex(of: f) ?? 0, score = -Double.infinity
        for t in g.owner.indices where g.owner[t] == f {
            let foes = enemyNeighbours(g, t)
            guard !foes.isEmpty else { continue }
            let pressure = foes.reduce(0.0) { $0 + Double(g.armies[$1]) } - Double(g.armies[t])
            let target = foes.map { value(g, $0, for: f) - Double(g.armies[$0]) * 0.3 }.max() ?? 0
            let s = target * (0.5 + g.player.aggression) + pressure * (1.2 - g.player.aggression) * 0.3
                + Double.random(in: 0..<0.5, using: &rng)
            if s > score { score = s; best = t }
        }
        return best
    }

    static func bestAttack(_ g: GameState) -> (Int, Int)? {
        let f = g.faction, aggr = g.player.aggression
        var best: (Int, Int)?, score = 0.0
        for from in g.owner.indices where g.owner[from] == f && g.armies[from] >= 2 {
            for to in g.board.adjacency[from] where g.owner[to] != f {
                let a = Double(g.armies[from] - 1), d = Double(g.armies[to])
                // Odds-like ratio; a cautious player wants a bigger edge.
                let edge = a / d
                guard edge >= 1.6 - aggr, a >= 2 || d == 1 else { continue }
                let s = edge * value(g, to, for: f)
                if s > score { score = s; best = (from, to) }
            }
        }
        return best
    }

    static func bestFortify(_ g: GameState) -> (Int, Int, Int)? {
        let f = g.faction
        let interior = g.owner.indices.filter { g.owner[$0] == f && g.armies[$0] > 1 && !threatened(g, $0) }
        guard let from = interior.max(by: { g.armies[$0] < g.armies[$1] }) else { return nil }
        let borders = g.owner.indices.filter { g.owner[$0] == f && threatened(g, $0) && g.connected(from, $0) }
        guard let to = borders.max(by: { pressure(g, $0) < pressure(g, $1) }) else { return nil }
        return (from, to, g.armies[from] - 1)
    }

    static func pressure(_ g: GameState, _ t: Int) -> Int {
        enemyNeighbours(g, t).reduce(0) { $0 + g.armies[$1] } - g.armies[t]
    }

    /// A throwaway RNG derived from the game's state so heuristics vary between runs but stay reproducible.
    private static func noise(_ g: GameState) -> SeededRNG {
        SeededRNG(seed: g.rng.state &+ UInt64(truncatingIfNeeded: g.round &* 7919) &+ UInt64(truncatingIfNeeded: g.reinforcements))
    }
}
