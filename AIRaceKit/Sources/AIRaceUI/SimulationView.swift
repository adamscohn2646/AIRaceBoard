import SwiftUI
import Charts
import AIRaceCore

/// Monte Carlo: run many all-computer games of a scenario and chart the results.
struct SimulationView: View {
    let scenario: Scenario
    @State private var config = SimulationConfig(runs: 500, maxRounds: 60, seed: 1)
    @State private var done = 0
    @State private var running: Task<Void, Never>?
    @State private var result: SimulationResult?
    @State private var exportCSV = false
    @State private var exportPNG = false

    private var players: [Faction] {
        scenario.factions.filter { f in !f.isNeutral && scenario.territories.contains { $0.owner == f.id } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                settings
                if running != nil {
                    ProgressView(value: Double(done), total: Double(config.runs)) { Text("Played \(done) of \(config.runs) games") }
                }
                if let r = result { SimulationResults(result: r) }
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Simulate: \(scenario.name)")
        .toolbar {
            if result != nil {
                Button { exportCSV = true } label: { Label("Export CSV", systemImage: "tablecells") }
                Button { exportPNG = true } label: { Label("Export chart image", systemImage: "photo") }
            }
        }
        // One exporter per view: SwiftUI presents only one fileExporter attached to the same view.
        .background(Color.clear.fileExporter(isPresented: $exportCSV, document: result.map { ExportFile(data: Data($0.csv().utf8), name: "simulation.csv") },
                                             contentType: .commaSeparatedText, defaultFilename: "simulation") { _ in })
        .background(Color.clear.fileExporter(isPresented: $exportPNG, document: exportPNG ? result.flatMap { r in
            Exporter.png(Tile { SimulationResults(result: r) }, width: 1100).map { ExportFile(data: $0, name: "simulation.png") } } : nil,
                                             contentType: .png, defaultFilename: "simulation") { _ in })
        .onDisappear { running?.cancel() }
    }

    private var settings: some View {
        Tile {
            Eyebrow(text: "Monte Carlo settings")
            Text("Every faction is played by the computer. Each game uses its own seed, so a run is repeatable.")
                .font(.callout).foregroundStyle(Theme.muted)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Games"); Stepper("\(config.runs)", value: $config.runs, in: 10...20_000, step: config.runs >= 1000 ? 500 : 50)
                }
                GridRow {
                    Text("Round cap"); Stepper("\(config.maxRounds)", value: $config.maxRounds, in: 5...500, step: 5)
                }
                GridRow {
                    Text("Seed")
                    TextField("Seed", value: $config.seed, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(maxWidth: 160)
                }
                GridRow { Text("Order"); Toggle("Shuffle turn order each game", isOn: $config.shuffleOrder) }
            }
            .foregroundStyle(Theme.text)
            DisclosureGroup("Aggression per player") {
                ForEach(players) { f in
                    HStack {
                        Dot(color: Theme.color(f)); Text(f.shortName).frame(width: 110, alignment: .leading)
                        AggressionSlider(value: Binding(get: { config.aggression[f.id] ?? 0.5 }, set: { config.aggression[f.id] = $0 }))
                    }
                }
            }
            .foregroundStyle(Theme.text)
            HStack {
                if running == nil {
                    Button { run() } label: { Label("Run \(config.runs) games", systemImage: "play.fill") }.buttonStyle(.borderedProminent)
                } else {
                    Button("Cancel", role: .cancel) { running?.cancel() }
                }
            }
        }
    }

    private func run() {
        done = 0
        result = nil
        let s = scenario, c = config
        running = Task {
            let r = await Simulator.run(s, config: c) { n in Task { @MainActor in done = max(done, n) } }
            if !Task.isCancelled { result = r }
            running = nil
        }
    }
}

/// Charts and tables of a finished Monte Carlo run.
struct SimulationResults: View {
    let result: SimulationResult
    private var s: Scenario { result.scenario }
    private var players: [Int] { result.players.sorted { result.winShare($0) > result.winShare($1) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Tile {
                Eyebrow(text: "Results")
                Text("\(result.games) games · mean length \(result.meanLength, specifier: "%.1f") rounds · \(result.capLeads.reduce(0, +)) stopped at the round cap")
                    .foregroundStyle(Theme.text)
            }
            Tile {
                Text("Who wins").font(.title3.bold()).foregroundStyle(Theme.text)
                Chart {
                    ForEach(players, id: \.self) { f in
                        BarMark(x: .value("Share", Double(result.outrightWins[f]) / Double(max(1, result.games))), y: .value("Player", s.factions[f].shortName))
                            .foregroundStyle(Theme.color(s.factions[f]))
                        BarMark(x: .value("Share", Double(result.capLeads[f]) / Double(max(1, result.games))), y: .value("Player", s.factions[f].shortName))
                            .foregroundStyle(Theme.color(s.factions[f]).opacity(0.45))
                    }
                }
                .chartXAxis { AxisMarks(format: FloatingPointFormatStyle<Double>.Percent()) }
                .frame(height: CGFloat(players.count) * 30 + 40)
                Text("Solid: won outright. Faded: led when the round cap stopped the game.").font(.caption).foregroundStyle(Theme.muted)
            }
            Tile {
                Text("Territories held by round (mean)").font(.title3.bold()).foregroundStyle(Theme.text)
                Chart {
                    ForEach(players, id: \.self) { f in
                        ForEach(Array(result.meanTerritories[f].enumerated()), id: \.offset) { r, v in
                            LineMark(x: .value("Round", r + 1), y: .value("Territories", v), series: .value("Player", s.factions[f].shortName))
                                .foregroundStyle(Theme.color(s.factions[f]))
                        }
                    }
                }
                .frame(height: 260)
                legend
            }
            Tile {
                Text("Armies by round (mean)").font(.title3.bold()).foregroundStyle(Theme.text)
                Chart {
                    ForEach(players, id: \.self) { f in
                        ForEach(Array(result.meanArmies[f].enumerated()), id: \.offset) { r, v in
                            LineMark(x: .value("Round", r + 1), y: .value("Armies", v), series: .value("Player", s.factions[f].shortName))
                                .foregroundStyle(Theme.color(s.factions[f]))
                        }
                    }
                }
                .frame(height: 260)
                legend
            }
            Tile {
                Text("Game length").font(.title3.bold()).foregroundStyle(Theme.text)
                Chart {
                    ForEach(result.lengths.sorted { $0.key < $1.key }, id: \.key) { k, v in
                        BarMark(x: .value("Rounds", k), y: .value("Games", v)).foregroundStyle(Theme.accent)
                    }
                }
                .frame(height: 200)
            }
            Tile {
                Text("Per player").font(.title3.bold()).foregroundStyle(Theme.text)
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        Eyebrow(text: "Player").gridColumnAlignment(.leading)
                        Eyebrow(text: "Wins"); Eyebrow(text: "Cap leads"); Eyebrow(text: "Win share"); Eyebrow(text: "Eliminated")
                    }
                    ForEach(players, id: \.self) { f in
                        GridRow {
                            HStack { Dot(color: Theme.color(s.factions[f])); Text(s.factions[f].shortName) }
                            Text("\(result.outrightWins[f])"); Text("\(result.capLeads[f])")
                            Text(result.winShare(f), format: .percent.precision(.fractionLength(1)))
                            Text(Double(result.eliminations[f]) / Double(max(1, result.games)), format: .percent.precision(.fractionLength(1)))
                        }
                        .monospacedDigit().foregroundStyle(Theme.text)
                    }
                }
            }
            Tile {
                Text("Monopoly rent: share of rounds each player held the whole continent").font(.title3.bold()).foregroundStyle(Theme.text)
                ForEach(s.continents.indices, id: \.self) { c in
                    let holders = s.factions.indices.filter { result.continentHolds[c][$0] > 0 }.sorted { result.continentHolds[c][$0] > result.continentHolds[c][$1] }
                    let split = result.roundsObserved - result.continentHolds[c].reduce(0, +)
                    HStack(alignment: .firstTextBaseline) {
                        Text(s.continents[c].name).fontWeight(.semibold).frame(width: 130, alignment: .leading)
                        Text((holders.map { "\(s.factions[$0].shortName) \(pct(result.continentHolds[c][$0]))" } + ["contested \(pct(split))"]).joined(separator: " · "))
                            .font(.callout).foregroundStyle(Theme.muted)
                    }
                    .foregroundStyle(Theme.text)
                }
            }
        }
    }

    private func pct(_ n: Int) -> String { String(format: "%.0f%%", 100 * Double(n) / Double(max(1, result.roundsObserved))) }

    private var legend: some View {
        FlowLayout(spacing: 12) {
            ForEach(players, id: \.self) { f in
                HStack(spacing: 5) { Dot(color: Theme.color(s.factions[f])); Text(s.factions[f].shortName).font(.caption).foregroundStyle(Theme.text) }
            }
        }
    }
}
