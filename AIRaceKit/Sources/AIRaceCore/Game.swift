import Foundation

public enum Controller: String, Codable, Sendable, CaseIterable {
    case human, computer
}

/// How one faction is played in a game or simulation.
public struct PlayerSetup: Codable, Hashable, Sendable {
    public var factionID: String
    public var controller: Controller
    /// 0 cautious … 1 reckless. Used by the computer player.
    public var aggression: Double
    public init(factionID: String, controller: Controller, aggression: Double = 0.5) {
        self.factionID = factionID; self.controller = controller; self.aggression = aggression
    }
}

public struct Card: Codable, Hashable, Sendable {
    public var territory: Int?
    public var kind: CardKind
    public init(territory: Int?, kind: CardKind) { self.territory = territory; self.kind = kind }
}

public struct Player: Codable, Sendable {
    public var faction: Int
    public var controller: Controller
    public var aggression: Double
    public var cards: [Card] = []
    public var alive = true
}

public enum Phase: Codable, Equatable, Sendable {
    case reinforce
    case attack
    /// A territory was just taken: move between `minimum` and all-but-one armies in.
    case occupy(from: Int, to: Int, minimum: Int)
    case fortify
    case over
}

public enum Outcome: String, Codable, Sendable {
    case elimination, territoryGoal, turnLimit
}

public struct Battle: Codable, Equatable, Sendable {
    public let from: Int, to: Int
    /// Dice after any strategy edge, highest first.
    public let attack: [Int], defend: [Int]
    /// How much the strategy edge added to each side's top die.
    public let attackEdge: Int, defendEdge: Int
    public let attackerLost: Int, defenderLost: Int
    public let conquered: Bool
}

public struct LogEntry: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let round: Int
    public let faction: Int
    public let text: String
}

/// Territories and armies per faction (indexed like `scenario.factions`) at the end of a round.
/// Round 0 is the starting board; a game that ends mid-round records its final board as that round.
public struct Snapshot: Codable, Equatable, Sendable {
    public let round: Int
    public let territories: [Int]
    public let armies: [Int]
    /// Per continent: the faction holding all of it, or -1.
    public let monopolies: [Int]
}

public enum GameError: Error, Equatable, LocalizedError {
    case wrongPhase, notYours, notAdjacent, notEnoughArmies, badDice, mustTrade, invalidSet, notConnected, badCount

    public var errorDescription: String? {
        switch self {
        case .wrongPhase: "That isn't allowed in this phase."
        case .notYours: "Pick a territory you hold, then one you don't."
        case .notAdjacent: "Those territories don't share a border."
        case .notEnoughArmies: "You need at least two armies to attack or move."
        case .badDice: "Roll 1 to 3 dice, and leave one army behind."
        case .mustTrade: "You hold five or more cards: trade a set first."
        case .invalidSet: "A set is three of a kind, one of each, or any two with a Breakthrough."
        case .notConnected: "Armies can only move through territory you or your allies hold."
        case .badCount: "That number of armies isn't allowed."
        }
    }
}

extension Board: Codable {
    public init(from decoder: Decoder) throws { self.init(try Scenario(from: decoder)) }
    public func encode(to encoder: Encoder) throws { try scenario.encode(to: encoder) }
}

/// The whole state of a game in progress. A value type: simulations copy it freely.
public struct GameState: Codable, Sendable {
    public let board: Board
    public var owner: [Int]
    public var armies: [Int]
    public var players: [Player]
    public var current = 0
    public var phase: Phase = .reinforce
    public var round = 1
    /// The game ends after this round and the leader wins. Starts as the scenario's limit; simulations lower it to their cap.
    public var roundLimit: Int?
    public var reinforcements = 0
    public var tradeCount = 0
    public var conqueredThisTurn = false
    public var deck: [Card] = []
    public var discard: [Card] = []
    public var winner: Int?
    public var outcome: Outcome?
    public var snapshots: [Snapshot] = []
    public var log: [LogEntry] = []
    public var logging: Bool
    public var rng: SeededRNG
    let originalOwner: [Int]

    public init(scenario: Scenario, setup: [PlayerSetup], seed: UInt64, shuffleOrder: Bool = false, logging: Bool = true) {
        let b = Board(scenario)
        board = b
        rng = SeededRNG(seed: seed)
        self.logging = logging
        roundLimit = scenario.turnLimit
        owner = scenario.territories.map { b.factionIndex[$0.owner] ?? 0 }
        originalOwner = owner
        armies = scenario.territories.map { max(1, $0.armies) }
        let byID = Dictionary(setup.map { ($0.factionID, $0) }, uniquingKeysWith: { a, _ in a })
        let o = owner
        players = scenario.factions.enumerated().compactMap { i, f in
            guard !f.isNeutral, o.contains(i) else { return nil }
            let s = byID[f.id] ?? PlayerSetup(factionID: f.id, controller: .computer)
            return Player(faction: i, controller: s.controller, aggression: s.aggression)
        }
        if shuffleOrder { players.shuffle(using: &rng) }
        let kinds: [CardKind] = [.talent, .compute, .trainingData]
        deck = scenario.territories.enumerated().map { i, t in Card(territory: i, kind: t.card == .wild ? kinds[i % 3] : t.card) }
            + [Card(territory: nil, kind: .wild), Card(territory: nil, kind: .wild)]
        deck.shuffle(using: &rng)
        snapshots = [snapshot(round: 0)]
        if players.count < 2 { finish(.elimination, players.first?.faction ?? 0); return }
        startTurn()
    }

    // MARK: Queries

    public var scenario: Scenario { board.scenario }
    public var player: Player { players[current] }
    public var faction: Int { players[current].faction }
    public var isOver: Bool { phase == .over }
    public var alivePlayers: [Player] { players.filter(\.alive) }
    public var mustTrade: Bool { phase == .reinforce && player.cards.count >= 5 }

    public func held(by f: Int) -> Int { owner.reduce(0) { $0 + ($1 == f ? 1 : 0) } }
    public func armies(of f: Int) -> Int { zip(owner, armies).reduce(0) { $0 + ($1.0 == f ? $1.1 : 0) } }
    public func ownsContinent(_ c: Int, _ f: Int) -> Bool { !board.members[c].isEmpty && board.members[c].allSatisfy { owner[$0] == f } }
    /// The brand label survives only while the original holder keeps the square.
    public func brand(_ t: Int) -> String? { owner[t] == originalOwner[t] ? scenario.territories[t].brand : nil }

    public func reinforcement(for f: Int) -> Int {
        var n = max(3, held(by: f) / 3)
        for c in board.members.indices where ownsContinent(c, f) { n += scenario.continents[c].bonus }
        return max(1, n)  // validation forbids negative bonuses; this keeps an unchecked board from stalling a turn
    }

    public static func tradeValue(_ k: Int) -> Int { k < 6 ? [4, 6, 8, 10, 12, 15][k] : 15 + 5 * (k - 5) }

    public static func isSet(_ cards: [Card]) -> Bool {
        guard cards.count == 3 else { return false }
        let kinds = cards.map(\.kind).filter { $0 != .wild }
        if kinds.count < 3 { return true }
        return Set(kinds).count != 2
    }

    /// Every valid set among the current player's cards, as index triples.
    public func sets() -> [[Int]] {
        let c = player.cards
        var out: [[Int]] = []
        for i in c.indices { for j in c.indices where j > i { for k in c.indices where k > j && Self.isSet([c[i], c[j], c[k]]) { out.append([i, j, k]) } } }
        return out
    }

    /// Whether armies can move from `a` to `b`: both held by one player, through land it or its allies hold.
    public func connected(_ a: Int, _ b: Int) -> Bool {
        let f = owner[a], d = board.dispositions[f]
        guard owner[b] == f else { return false }
        var seen: Set<Int> = [a], stack = [a]
        while let t = stack.popLast() {
            if t == b { return true }
            for n in board.adjacency[t] where (owner[n] == f || d[owner[n]] == .allies) && seen.insert(n).inserted { stack.append(n) }
        }
        return false
    }

    public func leader() -> Int {
        alivePlayers.map(\.faction).max { (held(by: $0), armies(of: $0)) < (held(by: $1), armies(of: $1)) } ?? faction
    }

    /// The territory that earns +2 armies if this set is traded: the first one the player holds.
    public func tradeBonus(_ set: [Int]) -> Int? {
        set.compactMap { player.cards.indices.contains($0) ? player.cards[$0].territory : nil }.first { owner[$0] == faction }
    }

    /// One set per distinct trade (mix of card kinds and bonus territory), sets that earn the +2 bonus first.
    public func tradeOptions() -> [[Int]] {
        let c = player.cards
        var seen = Set<String>(), out: [[Int]] = []
        for set in sets() {
            let key = set.map { c[$0].kind.rawValue }.sorted().joined(separator: "+") + "@\(tradeBonus(set) ?? -1)"
            if seen.insert(key).inserted { out.append(set) }
        }
        return out.filter { tradeBonus($0) != nil } + out.filter { tradeBonus($0) == nil }
    }

    // MARK: Actions

    public mutating func trade(_ indices: [Int]) throws {
        guard phase == .reinforce else { throw GameError.wrongPhase }
        let c = players[current].cards
        guard Set(indices).count == 3, indices.allSatisfy(c.indices.contains), Self.isSet(indices.map { c[$0] }) else { throw GameError.invalidSet }
        let traded = indices.map { c[$0] }
        let bonus = tradeBonus(indices)
        for i in indices.sorted(by: >) { players[current].cards.remove(at: i) }
        discard += traded
        let value = Self.tradeValue(tradeCount)
        tradeCount += 1
        reinforcements += value
        var note = ""
        if let t = bonus {
            armies[t] += 2
            note = " and +2 on \(scenario.territories[t].name)"
        }
        record("traded cards for \(value) armies\(note)")
    }

    public mutating func place(_ t: Int, _ n: Int = 1) throws {
        guard phase == .reinforce else { throw GameError.wrongPhase }
        guard !mustTrade else { throw GameError.mustTrade }
        guard owner[t] == faction else { throw GameError.notYours }
        guard n >= 1, n <= reinforcements else { throw GameError.badCount }
        armies[t] += n
        reinforcements -= n
        if reinforcements == 0 { phase = .attack }
    }

    @discardableResult
    public mutating func attack(from: Int, to: Int, dice: Int) throws -> Battle {
        guard phase == .attack else { throw GameError.wrongPhase }
        guard owner[from] == faction, owner[to] != faction else { throw GameError.notYours }
        guard board.adjacent(from, to) else { throw GameError.notAdjacent }
        guard armies[from] >= 2 else { throw GameError.notEnoughArmies }
        guard (1...3).contains(dice), dice < armies[from] else { throw GameError.badDice }
        var a = (0..<dice).map { _ in rng.die() }.sorted(by: >)
        var d = (0..<min(2, armies[to])).map { _ in rng.die() }.sorted(by: >)
        let ae = edge(board.attackPoints[faction]), de = edge(board.defensePoints[owner[to]])
        a[0] = min(6, a[0] + ae)
        d[0] = min(6, d[0] + de)
        var al = 0, dl = 0
        for (x, y) in zip(a, d) { if x > y { dl += 1 } else { al += 1 } }
        armies[from] -= al
        armies[to] -= dl
        let conquered = armies[to] == 0
        if conquered { conquer(from: from, to: to, dice: dice) }
        return Battle(from: from, to: to, attack: a, defend: d, attackEdge: ae, defendEdge: de,
                      attackerLost: al, defenderLost: dl, conquered: conquered)
    }

    /// One chance per strategy point to add 1 to the top die. Draws nothing without points, so games with
    /// strategies off roll exactly as before.
    private mutating func edge(_ points: Int) -> Int {
        let p = scenario.strategyEdge
        guard points > 0, p > 0 else { return 0 }
        return (0..<points).reduce(0) { n, _ in n + (Double.random(in: 0..<1, using: &rng) < p ? 1 : 0) }
    }

    /// Rolls the most dice repeatedly until the target falls or the attacker is down to one army.
    @discardableResult
    public mutating func blitz(from: Int, to: Int) throws -> [Battle] {
        var out: [Battle] = []
        repeat { out.append(try attack(from: from, to: to, dice: min(3, armies[from] - 1))) }
        while phase == .attack && owner[to] != faction && armies[from] > 1
        return out
    }

    private mutating func conquer(from: Int, to: Int, dice: Int) {
        let loser = owner[to]
        owner[to] = faction
        conqueredThisTurn = true
        phase = .occupy(from: from, to: to, minimum: max(1, min(dice, armies[from] - 1)))
        record("took \(scenario.territories[to].name) from \(scenario.factions[loser].name)")
        if let i = players.firstIndex(where: { $0.faction == loser }), !owner.contains(loser) {
            players[i].alive = false
            players[current].cards += players[i].cards
            players[i].cards = []
            record("eliminated \(scenario.factions[loser].name)")
        }
        if alivePlayers.count == 1 { finishAfterOccupy = .elimination }
        else if let g = scenario.territoryGoal, held(by: faction) >= g { finishAfterOccupy = .territoryGoal }
    }

    /// Set when a conquest ends the game; the game ends once the armies have moved in.
    public var finishAfterOccupy: Outcome?

    public mutating func occupy(_ n: Int) throws {
        guard case let .occupy(from, to, minimum) = phase else { throw GameError.wrongPhase }
        guard n >= minimum, n <= armies[from] - 1 else { throw GameError.badCount }
        armies[from] -= n
        armies[to] += n
        if let o = finishAfterOccupy { finish(o, faction); return }
        // Classic rule: six or more cards after an elimination must be traded at once.
        phase = player.cards.count >= 6 ? .reinforce : .attack
    }

    public mutating func endAttack() throws {
        guard phase == .attack else { throw GameError.wrongPhase }
        phase = .fortify
    }

    public mutating func fortify(from: Int, to: Int, count: Int) throws {
        guard phase == .fortify else { throw GameError.wrongPhase }
        guard owner[from] == faction, owner[to] == faction, from != to else { throw GameError.notYours }
        guard connected(from, to) else { throw GameError.notConnected }
        guard count >= 1, count < armies[from] else { throw GameError.badCount }
        armies[from] -= count
        armies[to] += count
        record("moved \(count) from \(scenario.territories[from].name) to \(scenario.territories[to].name)")
        try endTurn()
    }

    public mutating func endTurn() throws {
        guard phase == .attack || phase == .fortify else { throw GameError.wrongPhase }
        if conqueredThisTurn {
            if deck.isEmpty { deck = discard.shuffled(using: &rng); discard = [] }
            if let c = deck.popLast() { players[current].cards.append(c) }
        }
        var next = current
        repeat { next = (next + 1) % players.count } while !players[next].alive
        if next <= current {
            snapshots.append(snapshot(round: round))
            if let limit = roundLimit, round >= limit { current = next; finish(.turnLimit, leader()); return }
            round += 1
        }
        current = next
        startTurn()
    }

    /// Ends the game now with the current leader (used by simulations that hit their round cap).
    public mutating func stop() { if !isOver { finish(.turnLimit, leader()) } }

    // MARK: Internals

    private mutating func startTurn() {
        phase = .reinforce
        conqueredThisTurn = false
        reinforcements = reinforcement(for: faction)
    }

    private mutating func finish(_ o: Outcome, _ f: Int) {
        phase = .over
        winner = f
        outcome = o
        finishAfterOccupy = nil
        let s = snapshot(round: round)
        if snapshots.last?.round == s.round { snapshots[snapshots.count - 1] = s } else { snapshots.append(s) }
        record("wins (\(o == .elimination ? "last player standing" : o == .territoryGoal ? "territory goal" : "led at the round limit"))", as: f)
    }

    private func snapshot(round: Int) -> Snapshot {
        let n = scenario.factions.count
        var t = Array(repeating: 0, count: n), a = Array(repeating: 0, count: n)
        // An owner outside the player list only comes from an invalid board; it is left out rather than trapping.
        for (o, x) in zip(owner, armies) where t.indices.contains(o) { t[o] += 1; a[o] += x }
        let m = board.members.map { ts in ts.first.map { owner[$0] }.flatMap { f in ts.allSatisfy { owner[$0] == f } ? f : nil } ?? -1 }
        return Snapshot(round: round, territories: t, armies: a, monopolies: m)
    }

    private mutating func record(_ text: String, as f: Int? = nil) {
        // A board with no players (rejected by validation, but GameState can still be built from one) logs nothing.
        guard logging, !players.isEmpty || f != nil else { return }
        let who = f ?? faction
        guard scenario.factions.indices.contains(who) else { return }
        log.append(LogEntry(id: log.count, round: round, faction: who, text: "\(scenario.factions[who].name) \(text)"))
    }
}

public extension GameState {
    /// The board as it stands now, as a scenario, so every board/standings view renders games and scenarios alike.
    var currentScenario: Scenario {
        var s = scenario
        for i in s.territories.indices {
            s.territories[i].owner = s.factions[owner[i]].id
            s.territories[i].armies = armies[i]
            s.territories[i].brand = brand(i)
        }
        return s
    }
}
