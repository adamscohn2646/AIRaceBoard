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
    /// Strategy: open or closed weights. Older files have none, which is Mixed.
    public var weights: Weights
    /// Strategy: stance on regulatory capture. Older files have none, which is Limited.
    public var regulation: Regulation

    public init(id: String, name: String, shortName: String, color: String, isNeutral: Bool = false,
                weights: Weights = .mixed, regulation: Regulation = .limited) {
        self.id = id; self.name = name; self.shortName = shortName; self.color = color; self.isNeutral = isNeutral
        self.weights = weights; self.regulation = regulation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        shortName = try c.decode(String.self, forKey: .shortName)
        color = try c.decode(String.self, forKey: .color)
        isNeutral = try c.decode(Bool.self, forKey: .isNeutral)
        weights = try c.decodeIfPresent(Weights.self, forKey: .weights) ?? .mixed
        regulation = try c.decodeIfPresent(Regulation.self, forKey: .regulation) ?? .limited
    }

    /// Chances per attack roll to add 1 to the top die: Open weights and Fights capture give one each. Neutrals have none.
    public var attackPoints: Int { isNeutral ? 0 : (weights == .open ? 1 : 0) + (regulation == .fights ? 1 : 0) }
    /// Chances per defence roll to add 1 to the top die: Closed weights and Seeks capture give one each.
    public var defensePoints: Int { isNeutral ? 0 : (weights == .closed ? 1 : 0) + (regulation == .seeks ? 1 : 0) }
}

/// Strategy: whether a player's models are open. Open helps attacks, Closed helps defence, Mixed neither.
public enum Weights: String, Codable, CaseIterable, Sendable {
    case closed, mixed, open
    public var title: String { rawValue.capitalized }
}

/// Strategy: a player's stance on regulatory capture. Fights helps attacks, Seeks helps defence, Limited neither.
public enum Regulation: String, Codable, CaseIterable, Sendable {
    case seeks, limited, fights
    public var title: String {
        switch self {
        case .seeks: "Seeks capture"
        case .limited: "Limited"
        case .fights: "Fights capture"
        }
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
    case talent, compute, trainingData = "capital", wild  // "capital" keeps saved scenarios loading

    public var title: String {
        switch self {
        case .talent: "Talent"
        case .compute: "Compute"
        case .trainingData: "Training Data"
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

/// How two players regard each other. Computer players act on it; any pair not listed is Competitors.
public enum Disposition: String, Codable, CaseIterable, Sendable {
    /// Shared ownership or a binding tie: never attack each other, and move armies through each other's land.
    case allies
    /// Deals or investment while still competing: attack each other only when no one else can be attacked.
    case partners
    /// The default: normal targeting.
    case competitors
    /// Open conflict: preferred as targets when the odds are similar.
    case enemies

    public var title: String { rawValue.capitalized }
}

/// A disposition between two players. Symmetric: the order of `a` and `b` doesn't matter.
public struct Relation: Codable, Hashable, Sendable {
    public var a: String
    public var b: String
    public var disposition: Disposition
    public init(_ a: String, _ b: String, _ d: Disposition) { self.a = a; self.b = b; disposition = d }
    public func joins(_ x: String, _ y: String) -> Bool { (a == x && b == y) || (a == y && b == x) }
    public func touches(_ id: String) -> Bool { a == id || b == id }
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
    /// Dispositions that aren't Competitors. Older files have none.
    public var relations: [Relation]
    /// The chance each strategy point adds 1 to the top die (0...1). Older files use the default.
    public var strategyEdge: Double
    public static let defaultStrategyEdge = 0.15

    public init(id: String, name: String, date: String, summary: String, width: Double = 1360, height: Double = 820,
                factions: [Faction], continents: [Continent], territories: [Territory], links: [Link],
                territoryGoal: Int? = nil, turnLimit: Int? = nil, relations: [Relation] = [],
                strategyEdge: Double = Scenario.defaultStrategyEdge) {
        self.id = id; self.name = name; self.date = date; self.summary = summary; self.width = width; self.height = height
        self.factions = factions; self.continents = continents; self.territories = territories; self.links = links
        self.territoryGoal = territoryGoal; self.turnLimit = turnLimit; self.relations = relations
        self.strategyEdge = strategyEdge
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        date = try c.decode(String.self, forKey: .date)
        summary = try c.decode(String.self, forKey: .summary)
        width = try c.decode(Double.self, forKey: .width)
        height = try c.decode(Double.self, forKey: .height)
        factions = try c.decode([Faction].self, forKey: .factions)
        continents = try c.decode([Continent].self, forKey: .continents)
        territories = try c.decode([Territory].self, forKey: .territories)
        links = try c.decode([Link].self, forKey: .links)
        territoryGoal = try c.decodeIfPresent(Int.self, forKey: .territoryGoal)
        turnLimit = try c.decodeIfPresent(Int.self, forKey: .turnLimit)
        relations = try c.decodeIfPresent([Relation].self, forKey: .relations) ?? []
        strategyEdge = try c.decodeIfPresent(Double.self, forKey: .strategyEdge) ?? Scenario.defaultStrategyEdge
    }

    /// How two players regard each other. Competitors unless the scenario says otherwise.
    public func disposition(_ x: String, _ y: String) -> Disposition {
        relations.first { $0.joins(x, y) }?.disposition ?? .competitors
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
    public let perContinent: [Holding]

    public struct Holding: Hashable, Sendable {
        public let name: String
        public let count: Int
    }
}

public extension Scenario {
    /// Factions that hold something, sorted by territories then armies (as in the standings image).
    var standings: [Standing] {
        factions.compactMap { f in
            let held = territories.filter { $0.owner == f.id }
            guard !held.isEmpty else { return nil }
            let per = continents.compactMap { c -> Standing.Holding? in
                let n = held.filter { $0.continent == c.id }.count
                return n > 0 ? Standing.Holding(name: c.subtitle.isEmpty ? c.name : c.subtitle, count: n) : nil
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
