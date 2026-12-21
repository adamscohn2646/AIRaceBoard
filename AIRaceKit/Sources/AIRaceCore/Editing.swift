import Foundation

/// Scenario-editor operations and validation. Kept on the model so they are unit-tested without UI.
public extension Scenario {

    /// Problems that would make the scenario unplayable. Empty means valid.
    func validate() -> [String] {
        var issues: [String] = []
        func dupes<T>(_ items: [T], _ key: (T) -> String, _ what: String) {
            var seen = Set<String>()
            for i in items where !seen.insert(key(i)).inserted { issues.append("Duplicate \(what) id “\(key(i))”.") }
        }
        dupes(factions, \.id, "player"); dupes(continents, \.id, "continent"); dupes(territories, \.id, "territory")
        let fids = Set(factions.map(\.id)), cids = Set(continents.map(\.id)), tids = Set(territories.map(\.id))
        if name.trimmingCharacters(in: .whitespaces).isEmpty { issues.append("The scenario needs a name.") }
        if !(width > 0 && height > 0 && width.isFinite && height.isFinite) { issues.append("The board needs a positive width and height.") }
        if territories.count < 2 { issues.append("A board needs at least two territories.") }
        if continents.isEmpty { issues.append("A board needs at least one continent.") }
        for c in continents where c.bonus < 0 { issues.append("\(c.name)'s monopoly bonus can't be negative.") }
        for t in territories {
            if !fids.contains(t.owner) { issues.append("\(t.name) is held by a missing player.") }
            if !cids.contains(t.continent) { issues.append("\(t.name) is in a missing continent.") }
            if t.armies < 1 { issues.append("\(t.name) needs at least one army.") }
        }
        for l in links {
            if !tids.contains(l.a) || !tids.contains(l.b) { issues.append("A border points at a missing territory.") }
            if l.a == l.b { issues.append("A territory borders itself.") }
        }
        for (i, l) in links.enumerated() where links[..<i].contains(where: { $0.same(as: l) }) {
            issues.append("Duplicate border \(l.a)–\(l.b).")
        }
        for c in continents where !territories.contains(where: { $0.continent == c.id }) {
            issues.append("\(c.name) has no territories.")
        }
        let active = Set(territories.map(\.owner)).filter { id in factions.first { $0.id == id }?.isNeutral == false }
        if active.count < 2 { issues.append("At least two non-neutral players must hold territory.") }
        if !territories.isEmpty && connectedCount() != territories.count {
            issues.append("Some territories cannot be reached from the rest of the board.")
        }
        for (i, r) in relations.enumerated() {
            if !fids.contains(r.a) || !fids.contains(r.b) { issues.append("A disposition names a missing player.") }
            if r.a == r.b { issues.append("A player can't have a disposition toward itself.") }
            if relations[..<i].contains(where: { $0.joins(r.a, r.b) }) { issues.append("Two dispositions for \(r.a)–\(r.b).") }
        }
        if let g = territoryGoal, g < 1 || g > territories.count { issues.append("The territory goal must be between 1 and \(territories.count).") }
        if let l = turnLimit, l < 1 { issues.append("The round limit must be at least 1.") }
        if !(0...1).contains(strategyEdge) { issues.append("The strategy edge must be between 0% and 100%.") }
        return issues
    }

    private func connectedCount() -> Int {
        var adj: [String: [String]] = [:]
        for l in links { adj[l.a, default: []].append(l.b); adj[l.b, default: []].append(l.a) }
        var seen: Set<String> = [territories[0].id], stack = [territories[0].id]
        while let t = stack.popLast() { for n in adj[t, default: []] where seen.insert(n).inserted { stack.append(n) } }
        return seen.count
    }

    /// A lowercase id from a name, unique among `taken`.
    static func makeID(_ name: String, taken: some Collection<String>) -> String {
        let base = name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
        let root = base.isEmpty ? "item" : base
        var id = root, n = 2
        while taken.contains(id) { id = "\(root)-\(n)"; n += 1 }
        return id
    }

    @discardableResult
    mutating func addTerritory(name: String = "New territory", x: Double, y: Double) -> String {
        let id = Self.makeID(name, taken: territories.map(\.id))
        let owner = factions.first(where: { !$0.isNeutral })?.id ?? factions.first?.id ?? ""
        let kinds: [CardKind] = [.talent, .compute, .trainingData]
        territories.append(Territory(id: id, name: name, continent: continents.first?.id ?? "", x: x, y: y,
                                     owner: owner, armies: 1, card: kinds[territories.count % 3]))
        return id
    }

    mutating func removeTerritory(_ id: String) {
        territories.removeAll { $0.id == id }
        links.removeAll { $0.touches(id) }
    }

    /// Adds the border if missing, removes it if present. Returns true if the border now exists.
    @discardableResult
    mutating func toggleLink(_ a: String, _ b: String) -> Bool {
        guard a != b else { return false }
        let l = Link(a, b)
        if let i = links.firstIndex(where: { $0.same(as: l) }) { links.remove(at: i); return false }
        links.append(l); return true
    }

    func linked(_ a: String, _ b: String) -> Bool { links.contains { $0.same(as: Link(a, b)) } }

    @discardableResult
    mutating func addFaction(name: String = "New player", color: String = "#9AA3AD") -> String {
        let id = Self.makeID(name, taken: factions.map(\.id))
        factions.append(Faction(id: id, name: name, shortName: name, color: color))
        return id
    }

    /// Removes a player; its territories go to `heir`.
    mutating func removeFaction(_ id: String, heir: String) {
        guard id != heir, factions.contains(where: { $0.id == heir }) else { return }
        for i in territories.indices where territories[i].owner == id { territories[i].owner = heir; territories[i].brand = nil }
        factions.removeAll { $0.id == id }
        relations.removeAll { $0.touches(id) }
    }

    /// Sets how two players regard each other. Competitors, the default, is stored as no entry.
    mutating func setDisposition(_ x: String, _ y: String, _ d: Disposition) {
        guard x != y else { return }
        relations.removeAll { $0.joins(x, y) }
        if d != .competitors { relations.append(Relation(x, y, d)) }
    }

    @discardableResult
    mutating func addContinent(name: String = "New continent", x: Double = 40, y: Double = 40) -> String {
        let id = Self.makeID(name, taken: continents.map(\.id))
        continents.append(Continent(id: id, name: name, subtitle: "", bonus: 2, labelX: x, labelY: y))
        return id
    }

    /// Removes a continent; its territories move to `heir`.
    mutating func removeContinent(_ id: String, heir: String) {
        guard id != heir, continents.contains(where: { $0.id == heir }) else { return }
        for i in territories.indices where territories[i].continent == id { territories[i].continent = heir }
        continents.removeAll { $0.id == id }
    }

    /// Renames an id everywhere it is referenced (used when the editor changes a territory's id).
    mutating func renameTerritoryID(_ old: String, to new: String) -> Bool {
        guard old != new, !new.isEmpty, !territories.contains(where: { $0.id == new }),
              let i = territories.firstIndex(where: { $0.id == old }) else { return false }
        territories[i].id = new
        for j in links.indices {
            if links[j].a == old { links[j].a = new }
            if links[j].b == old { links[j].b = new }
        }
        return true
    }

    /// A copy with a fresh id, for editing a built-in.
    func duplicated(name: String? = nil) -> Scenario {
        var s = self
        s.id = UUID().uuidString.lowercased()
        s.name = name ?? "\(self.name) copy"
        return s
    }
}
