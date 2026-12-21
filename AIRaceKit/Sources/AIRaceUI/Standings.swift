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
    enum Tab: String, CaseIterable { case board = "Board", standings = "Standings", continents = "Continents", dispositions = "Dispositions", strategies = "Strategies" }
    @State private var tab = Tab.board

    private var tabs: some View { Picker("View", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } } }

    var body: some View {
        VStack(spacing: 12) {
            // Five tabs don't fit a phone as segments: fall back to a menu rather than cut the labels.
            ViewThatFits(in: .horizontal) {
                tabs.pickerStyle(.segmented).fixedSize().frame(maxWidth: 640)
                HStack { Eyebrow(text: "View"); tabs.pickerStyle(.menu); Spacer() }
            }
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
                ScrollView { DispositionsPanel(scenario: scenario).frame(maxWidth: 960) }
            case .strategies:
                ScrollView { StrategiesCard(scenario: scenario).frame(maxWidth: 960) }
            }
        }
    }
}
