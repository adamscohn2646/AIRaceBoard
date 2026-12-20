import Foundation

/// A scenario compiled to integer indices for fast play and simulation.
public struct Board: Sendable {
    public let scenario: Scenario
    public let adjacency: [[Int]]
    public let continentOf: [Int]
    public let members: [[Int]]
    public let factionIndex: [String: Int]
    public let territoryIndex: [String: Int]

    public init(_ s: Scenario) {
        scenario = s
        territoryIndex = Dictionary(uniqueKeysWithValues: s.territories.enumerated().map { ($1.id, $0) })
        factionIndex = Dictionary(uniqueKeysWithValues: s.factions.enumerated().map { ($1.id, $0) })
        let cIndex = Dictionary(uniqueKeysWithValues: s.continents.enumerated().map { ($1.id, $0) })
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
    }

    public var count: Int { scenario.territories.count }
    public func adjacent(_ a: Int, _ b: Int) -> Bool { adjacency[a].contains(b) }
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
