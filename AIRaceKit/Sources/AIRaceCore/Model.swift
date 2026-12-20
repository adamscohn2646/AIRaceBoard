import Foundation

/// A player colour on the board: a company or bloc, or a neutral holder that only defends.
public struct Faction: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Label under a territory, e.g. "Hyperscalers".
    public var shortName: String
    /// "#RRGGBB".
    public var color: String
    /// Neutrals (TSMC, Broadcom) never take a turn; they only defend.
    public var isNeutral: Bool

    public init(id: String, name: String, shortName: String, color: String, isNeutral: Bool = false) {
        self.id = id; self.name = name; self.shortName = shortName; self.color = color; self.isNeutral = isNeutral
    }
}

/// A market. Holding every territory in it pays `bonus` armies a turn: monopoly rent.
public struct Continent: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var subtitle: String
    public var bonus: Int
    public var labelX: Double
    public var labelY: Double

    public init(id: String, name: String, subtitle: String, bonus: Int, labelX: Double, labelY: Double) {
        self.id = id; self.name = name; self.subtitle = subtitle; self.bonus = bonus; self.labelX = labelX; self.labelY = labelY
    }
}

/// The three card kinds, themed to the metaphor, plus the wild card.
public enum CardKind: String, Codable, CaseIterable, Sendable {
    case talent, compute, capital, wild

    public var title: String {
        switch self {
        case .talent: "Talent"
        case .compute: "Compute"
        case .capital: "Capital"
        case .wild: "Breakthrough"
        }
    }
}

/// A square of market share.
public struct Territory: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var continent: String
    public var x: Double
    public var y: Double
    public var owner: String
    public var armies: Int
    /// Brand inside the owning faction, shown under the name (e.g. "xAI" for Musk). Cleared on capture.
    public var brand: String?
    /// What the square stands for (e.g. "Grok"). Shown in the continent ledger.
    public var detail: String?
    public var card: CardKind

    public init(id: String, name: String, continent: String, x: Double, y: Double, owner: String, armies: Int,
                brand: String? = nil, detail: String? = nil, card: CardKind = .talent) {
        self.id = id; self.name = name; self.continent = continent; self.x = x; self.y = y
        self.owner = owner; self.armies = armies; self.brand = brand; self.detail = detail; self.card = card
    }
}

/// An undirected border. Links longer than half the board are drawn wrapping off the edges.
public struct Link: Codable, Hashable, Sendable {
    public var a: String
    public var b: String
    public init(_ a: String, _ b: String) { self.a = a; self.b = b }
    public func touches(_ id: String) -> Bool { a == id || b == id }
    public func same(as other: Link) -> Bool { (a == other.a && b == other.b) || (a == other.b && b == other.a) }
}

/// A whole board: map, holders, armies and rules knobs. Stored as JSON.
public struct Scenario: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// "State of play" date, free text, e.g. "16 November 2026".
    public var date: String
    public var summary: String
    public var width: Double
    public var height: Double
    public var factions: [Faction]
    public var continents: [Continent]
    public var territories: [Territory]
    public var links: [Link]
    /// Win immediately on holding this many territories. nil: off.
    public var territoryGoal: Int?
    /// Rounds before the game ends and the leader wins. nil: play to elimination.
    public var turnLimit: Int?

    public init(id: String, name: String, date: String, summary: String, width: Double = 1360, height: Double = 820,
                factions: [Faction], continents: [Continent], territories: [Territory], links: [Link],
                territoryGoal: Int? = nil, turnLimit: Int? = nil) {
        self.id = id; self.name = name; self.date = date; self.summary = summary; self.width = width; self.height = height
        self.factions = factions; self.continents = continents; self.territories = territories; self.links = links
        self.territoryGoal = territoryGoal; self.turnLimit = turnLimit
    }

    public func faction(_ id: String) -> Faction? { factions.first { $0.id == id } }
    public func continent(_ id: String) -> Continent? { continents.first { $0.id == id } }
    public func territory(_ id: String) -> Territory? { territories.first { $0.id == id } }
}

// MARK: - Derived standings (shared by the board header, standings table and continent ledgers)

public struct Standing: Identifiable, Hashable, Sendable {
    public var id: String { faction.id }
    public let faction: Faction
    public let territories: Int
    public let armies: Int
    /// Territories held per continent, in board order, omitting zeros.
    public let perContinent: [(name: String, count: Int)]

    public static func == (l: Standing, r: Standing) -> Bool { l.faction == r.faction && l.territories == r.territories && l.armies == r.armies }
    public func hash(into h: inout Hasher) { h.combine(faction); h.combine(territories); h.combine(armies) }
}

public extension Scenario {
    /// Factions that hold something, sorted by territories then armies (as in the standings image).
    var standings: [Standing] {
        factions.compactMap { f in
            let held = territories.filter { $0.owner == f.id }
            guard !held.isEmpty else { return nil }
            let per = continents.compactMap { c -> (String, Int)? in
                let n = held.filter { $0.continent == c.id }.count
                return n > 0 ? (c.subtitle.isEmpty ? c.name : c.subtitle, n) : nil
            }
            return Standing(faction: f, territories: held.count, armies: held.reduce(0) { $0 + $1.armies }, perContinent: per)
        }
        .sorted { ($0.territories, $0.armies) > ($1.territories, $1.armies) }
    }

    /// Territories of a continent, tallest stack first.
    func ledger(_ continentID: String) -> [Territory] {
        territories.filter { $0.continent == continentID }.sorted { ($0.armies, $1.name) > ($1.armies, $0.name) }
    }

    /// "Contested: Nvidia 4, Neutral 2, …" counts per holder within a continent.
    func holders(of continentID: String) -> [(faction: Faction, count: Int)] {
        let ts = territories.filter { $0.continent == continentID }
        return factions.compactMap { f in
            let n = ts.filter { $0.owner == f.id }.count
            return n > 0 ? (f, n) : nil
        }.sorted { $0.count > $1.count }
    }
}
