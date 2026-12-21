import SwiftUI
import AIRaceCore

/// The "standings.png" card: player, territories, armies, where.
struct StandingsCard: View {
    let scenario: Scenario
    var body: some View {
        Tile {
            CardTitle(scenario: scenario, title: "Standings")
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Eyebrow(text: "Player"); Eyebrow(text: "Territories").gridColumnAlignment(.trailing)
                    Eyebrow(text: "Armies").gridColumnAlignment(.trailing); Eyebrow(text: "Where")
                }
                ForEach(scenario.standings) { s in
                    Divider().overlay(Theme.rule)
                    GridRow(alignment: .firstTextBaseline) {
                        HStack(spacing: 8) { Dot(color: Theme.color(s.faction)); Text(s.faction.name).fontWeight(.semibold) }
                        Text("\(s.territories)").monospacedDigit()
                        Text("\(s.armies)").monospacedDigit()
                        Text(s.perContinent.map { "\($0.name) \($0.count)" }.joined(separator: "; ")).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Theme.text)
                }
            }
        }
    }
}

/// One continent's ledger: holders count line and each territory, tallest stack first.
struct ContinentCard: View {
    let scenario: Scenario
    let continent: Continent
    var body: some View {
        Tile {
            CardTitle(scenario: scenario, title: continent.name)
            Text(continent.subtitle).foregroundStyle(Theme.muted)
            Text(holdersLine)
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
            Text("Monopoly rent: +\(continent.bonus) armies a turn").font(.caption).foregroundStyle(Theme.muted)
            VStack(spacing: 0) {
                ForEach(scenario.ledger(continent.id)) { t in
                    Divider().overlay(Theme.rule)
                    HStack(alignment: .firstTextBaseline) {
                        Dot(color: Theme.color(scenario.faction(t.owner)))
                        Text(t.name).foregroundStyle(Theme.text)
                        Text([t.brand ?? scenario.faction(t.owner)?.shortName, t.detail].compactMap { $0 }.joined(separator: ", "))
                            .font(.footnote).foregroundStyle(Theme.muted)
                        Spacer()
                        Text("\(t.armies)").fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.text)
                    }
                    .padding(.vertical, 8)
                }
                Divider().overlay(Theme.rule)
            }
        }
    }
}

extension ContinentCard {
    /// "Held by Musk (4)" for a monopoly, otherwise "Contested: Nvidia 4, Neutral 2, …".
    var holdersLine: String {
        let h = scenario.holders(of: continent.id)
        if h.count == 1, let only = h.first { return "Held by \(only.faction.shortName) (\(only.count))" }
        return "Contested: " + h.map { "\($0.faction.shortName) \($0.count)" }.joined(separator: ", ")
    }
}

/// The non-default dispositions, grouped Allies, Partners, Enemies. Everyone else is Competitors.
struct DispositionsCard: View {
    let scenario: Scenario
    var body: some View {
        Tile {
            CardTitle(scenario: scenario, title: "Dispositions")
            ForEach(Disposition.allCases.filter { $0 != .competitors }, id: \.self) { d in
                let pairs = scenario.relations.filter { $0.disposition == d }
                if !pairs.isEmpty {
                    Eyebrow(text: d.title).padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(pairs, id: \.self) { r in
                            Divider().overlay(Theme.rule)
                            HStack(spacing: 8) {
                                Dot(color: Theme.color(scenario.faction(r.a))); Text(scenario.faction(r.a)?.shortName ?? r.a)
                                Text("–").foregroundStyle(Theme.muted)
                                Dot(color: Theme.color(scenario.faction(r.b))); Text(scenario.faction(r.b)?.shortName ?? r.b)
                                Spacer()
                            }
                            .foregroundStyle(Theme.text).padding(.vertical, 6)
                        }
                    }
                }
            }
            Text(scenario.relations.isEmpty ? "Every pair of players are Competitors." : "Every other pair are Competitors.")
                .font(.footnote).foregroundStyle(Theme.muted).padding(.top, 6)
            Text("Computer players never attack Allies (until only Allies are left) and move armies through their land; attack Partners only when no one else can be attacked; and prefer Enemies as targets when the odds are similar.")
                .font(.footnote).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CardTitle: View {
    let scenario: Scenario
    let title: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("AI Race Board").font(.title3.bold()).foregroundStyle(Theme.text)
            Spacer()
            Eyebrow(text: scenario.date)
        }
        Text(title).font(.title.bold()).foregroundStyle(Theme.text)
    }
}

/// Board / Standings / Continents tabs: the tracker view of any scenario or game in progress.
struct ScenarioOverview: View {
    let scenario: Scenario
    enum Tab: String, CaseIterable { case board = "Board", standings = "Standings", continents = "Continents", dispositions = "Dispositions" }
    @State private var tab = Tab.board

    var body: some View {
        VStack(spacing: 12) {
            Picker("View", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).frame(maxWidth: 520)
            switch tab {
            case .board:
                VStack(alignment: .leading, spacing: 10) {
                    BoardHeader(scenario: scenario)
                    ZoomableBoard(scenario: scenario)
                    Legend(scenario: scenario)
                }
            case .standings:
                ScrollView { StandingsCard(scenario: scenario) }
            case .continents:
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14, alignment: .top)], spacing: 14) {
                        ForEach(scenario.continents) { ContinentCard(scenario: scenario, continent: $0) }
                    }
                }
            case .dispositions:
                ScrollView { DispositionsCard(scenario: scenario).frame(maxWidth: 640) }
            }
        }
    }
}
