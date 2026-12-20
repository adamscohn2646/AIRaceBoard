import Foundation

/// Monte Carlo settings: every faction is played by the computer.
public struct SimulationConfig: Codable, Hashable, Sendable {
    public var runs: Int
    /// Games still running after this many rounds stop, and the leader is recorded.
    public var maxRounds: Int
    public var seed: UInt64
    public var shuffleOrder: Bool
    /// Aggression per faction id; missing ids use 0.5.
    public var aggression: [String: Double]

    public init(runs: Int = 200, maxRounds: Int = 60, seed: UInt64 = 1, shuffleOrder: Bool = true, aggression: [String: Double] = [:]) {
        self.runs = runs; self.maxRounds = maxRounds; self.seed = seed; self.shuffleOrder = shuffleOrder; self.aggression = aggression
    }
}

/// One finished game, reduced to what the statistics need.
public struct GameSummary: Sendable {
    public let winner: Int
    public let outcome: Outcome
    public let rounds: Int
    public let snapshots: [Snapshot]
    public let eliminated: [Bool]
}

/// Aggregated statistics, indexed like `scenario.factions` / `scenario.continents`.
public struct SimulationResult: Sendable {
    public let scenario: Scenario
    public let config: SimulationConfig
    public let games: Int
    /// Wins by elimination or territory goal.
    public let outrightWins: [Int]
    /// Games stopped at the round cap that this faction was leading.
    public let capLeads: [Int]
    public let eliminations: [Int]
    /// [continent][faction] rounds (summed over all games) in which that faction held the whole continent.
    public let continentHolds: [[Int]]
    /// Rounds observed across all games: the denominator for `continentHolds`.
    public let roundsObserved: Int
    /// Game length (rounds) → number of games.
    public let lengths: [Int: Int]
    /// [faction][round-1] mean territories held at the start of that round (games carry their final value forward).
    public let meanTerritories: [[Double]]
    /// [faction][round-1] mean armies.
    public let meanArmies: [[Double]]

    /// Factions that took part (non-neutral and holding territory at the start).
    public var players: [Int] {
        scenario.factions.indices.filter { i in !scenario.factions[i].isNeutral && scenario.territories.contains { $0.owner == scenario.factions[i].id } }
    }
    public func winShare(_ f: Int) -> Double { games == 0 ? 0 : Double(outrightWins[f] + capLeads[f]) / Double(games) }
    public var meanLength: Double {
        games == 0 ? 0 : Double(lengths.reduce(0) { $0 + $1.key * $1.value }) / Double(games)
    }

    /// One row per faction: wins, cap leads, eliminations, mean final territories.
    public func csv() -> String {
        var rows = ["faction,outright_wins,cap_leads,win_share,eliminated,mean_final_territories,mean_final_armies"]
        for f in players {
            let fin = meanTerritories[f].last ?? 0, arm = meanArmies[f].last ?? 0
            rows.append([scenario.factions[f].name.replacingOccurrences(of: ",", with: ";"), "\(outrightWins[f])", "\(capLeads[f])",
                         String(format: "%.4f", winShare(f)), "\(eliminations[f])", String(format: "%.2f", fin), String(format: "%.2f", arm)]
                .joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }
}

public enum Simulator {

    /// Plays one all-computer game to the end or the round cap.
    public static func play(_ scenario: Scenario, config: SimulationConfig, index: Int) -> GameSummary {
        let setup = scenario.factions.map { PlayerSetup(factionID: $0.id, controller: .computer, aggression: config.aggression[$0.id] ?? 0.5) }
        var g = GameState(scenario: scenario, setup: setup, seed: config.seed &+ UInt64(index) &* 0x9E37_79B9, shuffleOrder: config.shuffleOrder, logging: false)
        while !g.isOver {
            if g.round > config.maxRounds { g.stop(); break }
            ComputerPlayer.playTurn(&g)
        }
        let n = scenario.factions.count
        return GameSummary(winner: g.winner ?? 0, outcome: g.outcome ?? .turnLimit, rounds: min(g.round, config.maxRounds),
                           snapshots: g.snapshots,
                           eliminated: (0..<n).map { f in g.players.contains { $0.faction == f && !$0.alive } })
    }

    /// Runs `config.runs` games across all cores. `progress` receives the number finished so far.
    public static func run(_ scenario: Scenario, config: SimulationConfig,
                           progress: (@Sendable (Int) -> Void)? = nil) async -> SimulationResult {
        let workers = max(1, min(ProcessInfo.processInfo.activeProcessorCount, config.runs))
        let counter = Counter()
        let summaries = await withTaskGroup(of: [GameSummary].self) { group in
            for w in 0..<workers {
                group.addTask {
                    var out: [GameSummary] = []
                    for i in stride(from: w, to: config.runs, by: workers) {
                        if Task.isCancelled { break }
                        out.append(play(scenario, config: config, index: i))
                        let done = await counter.increment()
                        progress?(done)
                    }
                    return out
                }
            }
            var all: [GameSummary] = []
            for await part in group { all += part }
            return all
        }
        return aggregate(scenario, config: config, summaries)
    }

    public static func aggregate(_ scenario: Scenario, config: SimulationConfig, _ games: [GameSummary]) -> SimulationResult {
        let n = scenario.factions.count, cn = scenario.continents.count
        var wins = Array(repeating: 0, count: n), caps = wins, elim = wins
        var holds = Array(repeating: Array(repeating: 0, count: n), count: cn), observed = 0
        var lengths: [Int: Int] = [:]
        let maxR = max(1, games.map { $0.snapshots.last?.round ?? 1 }.max() ?? 1)
        var terr = Array(repeating: Array(repeating: 0.0, count: maxR), count: n), arm = terr
        for g in games {
            if g.outcome == .turnLimit { caps[g.winner] += 1 } else { wins[g.winner] += 1 }
            for f in 0..<n where g.eliminated[f] { elim[f] += 1 }
            for s in g.snapshots { for (c, o) in s.monopolies.enumerated() where o >= 0 { holds[c][o] += 1 } }
            observed += g.snapshots.count
            lengths[g.rounds, default: 0] += 1
            var k = 0
            for r in 1...maxR {
                while k + 1 < g.snapshots.count && g.snapshots[k + 1].round <= r { k += 1 }
                let s = g.snapshots[k]
                for f in 0..<n { terr[f][r - 1] += Double(s.territories[f]); arm[f][r - 1] += Double(s.armies[f]) }
            }
        }
        let div = Double(max(1, games.count))
        return SimulationResult(scenario: scenario, config: config, games: games.count, outrightWins: wins, capLeads: caps,
                                eliminations: elim, continentHolds: holds, roundsObserved: observed, lengths: lengths,
                                meanTerritories: terr.map { $0.map { $0 / div } }, meanArmies: arm.map { $0.map { $0 / div } })
    }
}

private actor Counter {
    var value = 0
    func increment() -> Int { value += 1; return value }
}
