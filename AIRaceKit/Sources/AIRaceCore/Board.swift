import Foundation

/// A scenario compiled to integer indices for fast play and simulation.
public struct Board: Sendable {
    public let scenario: Scenario
    public let adjacency: [[Int]]
    public let continentOf: [Int]
    public let members: [[Int]]
    public let factionIndex: [String: Int]
    public let territoryIndex: [String: Int]
    /// `dispositions[f][g]`: how faction f regards faction g, by index.
    public let dispositions: [[Disposition]]
    /// Strategy points per faction, by index.
    public let attackPoints: [Int], defensePoints: [Int]

    public init(_ s: Scenario) {
        scenario = s
        // Duplicate ids are a validation error, not a crash: the first one wins so an invalid board can still be drawn and fixed.
        territoryIndex = s.territories.firstIndexByID
        factionIndex = s.factions.firstIndexByID
        let cIndex = s.continents.firstIndexByID
        var adj = Array(repeating: [Int](), count: s.territories.count)
        for l in s.links {
            guard let a = territoryIndex[l.a], let b = territoryIndex[l.b], a != b, !adj[a].contains(b) else { continue }
            adj[a].append(b); adj[b].append(a)
        }
        adjacency = adj
        continentOf = s.territories.map { cIndex[$0.continent] ?? 0 }
        var m = Array(repeating: [Int](), count: s.continents.count)
        for (t, c) in continentOf.enumerated() where c < m.count { m[c].append(t) }
        members = m
        var d = Array(repeating: Array(repeating: Disposition.competitors, count: s.factions.count), count: s.factions.count)
        for r in s.relations {
            guard let a = factionIndex[r.a], let b = factionIndex[r.b], a != b else { continue }
            d[a][b] = r.disposition; d[b][a] = r.disposition
        }
        dispositions = d
        attackPoints = s.factions.map(\.attackPoints)
        defensePoints = s.factions.map(\.defensePoints)
    }

    public var count: Int { scenario.territories.count }
    public func adjacent(_ a: Int, _ b: Int) -> Bool { adjacency[a].contains(b) }
}

public extension Array where Element: Identifiable, Element.ID == String {
    /// Index of the first element with each id (duplicates are ignored rather than trapping).
    var firstIndexByID: [String: Int] {
        Dictionary(enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

/// SplitMix64: small, fast, seedable and Codable so saved games and simulations replay exactly.
public struct SeededRNG: RandomNumberGenerator, Codable, Sendable {
    public var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    public mutating func die() -> Int { Int.random(in: 1...6, using: &self) }
}
