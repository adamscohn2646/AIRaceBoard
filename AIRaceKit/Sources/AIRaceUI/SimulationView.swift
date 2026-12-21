import SwiftUI
import Charts
import AIRaceCore

/// Monte Carlo: run many all-computer games of a scenario and chart the results.
struct SimulationView: View {
    @Environment(Library.self) private var library
    let scenario: Scenario
    @State private var config = SimulationConfig(runs: 500, maxRounds: 60, seed: 1)
    @State private var done = 0
    /// Games in the run under way (settings can't change it mid-run).
    @State private var total = 0
    @State private var running: Task<Void, Never>?
    @State private var result: SimulationResult?
    /// The same run with dispositions off, when comparing.
    @State private var without: SimulationResult?
    @State private var mode = DispositionMode.on
    /// In a comparison, which run's full charts to show.
    @State private var detailOn = true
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
                    ProgressView(value: Double(min(done, total)), total: Double(max(1, total))) { Text("Played \(done) of \(total) games") }
                }
                if let r = result {
                    if let off = without {
                        DispositionComparison(on: r, off: off)
                        Picker("Details", selection: $detailOn) {
                            Text("Details: dispositions on").tag(true); Text("Details: dispositions off").tag(false)
                        }
                        .pickerStyle(.segmented).frame(maxWidth: 480)
                    }
                    SimulationResults(result: shown ?? r)
                }
            }
            .padding()
        }
        .background(Theme.page)
        .navigationTitle("Simulate: \(scenario.name)")
        .toolbar {
            if result != nil {
                Button { exportCSV = true } label: { Label("Export CSV", systemImage: "tablecells") }
                Button { exportPNG = true } label: { Label("Export chart image", systemImage: "photo") }
            }
        }
        // One exporter per view: SwiftUI presents only one fileExporter attached to the same view.
        .background(Color.clear.fileExporter(isPresented: $exportCSV, document: exportCSV ? csvFile : nil,
                                             contentType: .commaSeparatedText, defaultFilename: "simulation") { library.report($0) })
        .background(Color.clear.fileExporter(isPresented: $exportPNG, document: exportPNG ? pngFile : nil,
                                             contentType: .png, defaultFilename: "simulation") { library.report($0) })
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
                if !scenario.relations.isEmpty {
                    GridRow {
                        Text("Dispositions")
                        Picker("Dispositions", selection: $mode) { ForEach(DispositionMode.allCases, id: \.self) { Text($0.rawValue) } }
                            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300)
                    }
                }
            }
            .foregroundStyle(Theme.text)
            .disabled(running != nil).opacity(running != nil ? 0.5 : 1)
            if !scenario.relations.isEmpty {
                Text("Off plays every pair as Competitors: no alliances, and armies move only through their own land. Compare plays the same games with the same seeds both ways.")
                    .font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("Aggression per player") {
                ForEach(players) { f in
                    HStack {
                        Dot(color: Theme.color(f)); Text(f.shortName).frame(width: 110, alignment: .leading)
                        AggressionSlider(value: Binding(get: { config.aggression[f.id] ?? 0.5 }, set: { config.aggression[f.id] = $0 }))
                    }
                }
            }
            .foregroundStyle(Theme.text)
            .disabled(running != nil).opacity(running != nil ? 0.5 : 1)
            if !problems.isEmpty {
                Text("Fix this scenario in the editor before simulating: " + problems.joined(separator: " ")).font(.callout).foregroundStyle(.red)
            }
            HStack {
                if running == nil {
                    Button { run() } label: { Label(mode == .compare ? "Run \(config.runs) games each way" : "Run \(config.runs) games", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent)
                        .disabled(!problems.isEmpty)
                } else {
                    Button("Cancel", role: .cancel) { running?.cancel() }
                }
            }
        }
    }

    private var problems: [String] { scenario.validate() }

    private var shown: SimulationResult? { without != nil && !detailOn ? without : result }

    private var csvFile: ExportFile? {
        guard let r = result else { return nil }
        let text = without.map { SimulationResult.comparisonCSV(on: r, off: $0) } ?? r.csv()
        return ExportFile(data: Data(text.utf8), name: "simulation.csv")
    }

    private var pngFile: ExportFile? {
        guard let r = shown ?? result else { return nil }
        let card = VStack(spacing: 16) {
            if let on = result, let off = without { DispositionComparison(on: on, off: off) }
            Tile { SimulationResults(result: r) }
        }
        return Exporter.png(card, width: 1100).map { ExportFile(data: $0, name: "simulation.png") }
    }

    private func run() {
        guard problems.isEmpty else { return }
        // A scenario without dispositions plays the same either way, so it always runs once.
        let m = scenario.relations.isEmpty ? .on : mode
        done = 0
        total = m == .compare ? 2 * config.runs : config.runs
        result = nil; without = nil; detailOn = true
        let s = scenario, runs = config.runs
        var c = config
        c.useDispositions = m != .off
        running = Task {
            let r = await Simulator.run(s, config: c) { n in Task { @MainActor in done = max(done, n) } }
            guard !Task.isCancelled else { running = nil; return }
            if m == .compare {
                c.useDispositions = false
                let off = await Simulator.run(s, config: c) { n in Task { @MainActor in done = max(done, runs + n) } }
                guard !Task.isCancelled else { running = nil; return }
                without = off
            }
            result = r
            running = nil
        }
    }
}

enum DispositionMode: String, CaseIterable { case on = "On", off = "Off", compare = "Compare" }

/// Dispositions on vs off: win share per player from the same games and seeds, and the change.
struct DispositionComparison: View {
    let on: SimulationResult
    let off: SimulationResult
    private var s: Scenario { on.scenario }
    private var players: [Int] { on.players.sorted { on.winShare($0) > on.winShare($1) } }

    var body: some View {
        Tile {
            Text("Dispositions on vs off").font(.title3.bold()).foregroundStyle(Theme.text)
            Text("\(on.games) games each way with the same seeds; only dispositions differ. Mean length \(on.meanLength, specifier: "%.1f") rounds on, \(off.meanLength, specifier: "%.1f") off.")
                .font(.callout).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            Chart {
                ForEach(players, id: \.self) { f in
                    BarMark(x: .value("Win share", on.winShare(f)), y: .value("Player", s.factions[f].shortName))
                        .foregroundStyle(Theme.color(s.factions[f])).position(by: .value("Dispositions", "On"))
                    BarMark(x: .value("Win share", off.winShare(f)), y: .value("Player", s.factions[f].shortName))
                        .foregroundStyle(Theme.color(s.factions[f]).opacity(0.35)).position(by: .value("Dispositions", "Off"))
                }
            }
            .chartXAxis { AxisMarks(format: FloatingPointFormatStyle<Double>.Percent()) }
            .frame(height: CGFloat(players.count) * 40 + 40)
            Text("Solid: dispositions on. Faded: off. Win share counts outright wins and leads at the round cap.").font(.caption).foregroundStyle(Theme.muted)
            Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Eyebrow(text: "Player").gridColumnAlignment(.leading)
                    Eyebrow(text: "On"); Eyebrow(text: "Off"); Eyebrow(text: "Change")
                }
                ForEach(players, id: \.self) { f in
                    let change = (on.winShare(f) - off.winShare(f)) * 100
                    GridRow {
                        HStack { Dot(color: Theme.color(s.factions[f])); Text(s.factions[f].shortName) }
                        Text(on.winShare(f), format: .percent.precision(.fractionLength(1)))
                        Text(off.winShare(f), format: .percent.precision(.fractionLength(1)))
                        Text(String(format: "%+.1f pts", change))
                            .foregroundStyle(abs(change) < 0.05 ? Theme.muted : change > 0 ? Disposition.allies.color : Disposition.enemies.color)
                    }
                    .monospacedDigit().foregroundStyle(Theme.text)
                }
            }
        }
    }
}

/// Charts and tables of a finished Monte Carlo run.
struct SimulationResults: View {
    let result: SimulationResult
    private var s: Scenario { result.scenario }
    private var players: [Int] { result.players.sorted { result.winShare($0) > result.winShare($1) } }

    /// A player's label in charts and tables. Charts group by label, so a short name two players share gets the full name (or id).
    private func label(_ f: Int) -> String {
        let fs = s.factions, short = fs[f].shortName
        if fs.indices.filter({ fs[$0].shortName == short }).count == 1 { return short }
        return fs.indices.filter({ fs[$0].name == fs[f].name }).count == 1 ? fs[f].name : "\(fs[f].name) (\(fs[f].id))"
    }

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
                        BarMark(x: .value("Share", Double(result.outrightWins[f]) / Double(max(1, result.games))), y: .value("Player", label(f)))
                            .foregroundStyle(Theme.color(s.factions[f]))
                        BarMark(x: .value("Share", Double(result.capLeads[f]) / Double(max(1, result.games))), y: .value("Player", label(f)))
                            .foregroundStyle(Theme.color(s.factions[f]).opacity(0.45))
                    }
                }
                .chartXAxis { AxisMarks(format: FloatingPointFormatStyle<Double>.Percent()) }
                .frame(height: CGFloat(players.count) * 30 + 40)
                Text("Solid: won outright. Faded: led when the round cap stopped the game.").font(.caption).foregroundStyle(Theme.muted)
            }
            Tile {
                Text("Territories held at the end of each round (mean; round 0 is the start)").font(.title3.bold()).foregroundStyle(Theme.text)
                Chart {
                    ForEach(players, id: \.self) { f in
                        ForEach(Array(result.meanTerritories[f].enumerated()), id: \.offset) { r, v in
                            LineMark(x: .value("Round", r), y: .value("Territories", v), series: .value("Player", label(f)))
                                .foregroundStyle(Theme.color(s.factions[f]))
                        }
                    }
                }
                .frame(height: 260)
                legend
            }
            Tile {
                Text("Armies at the end of each round (mean)").font(.title3.bold()).foregroundStyle(Theme.text)
                Chart {
                    ForEach(players, id: \.self) { f in
                        ForEach(Array(result.meanArmies[f].enumerated()), id: \.offset) { r, v in
                            LineMark(x: .value("Round", r), y: .value("Armies", v), series: .value("Player", label(f)))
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
                        // A bar 0.8 rounds wide: an Int x axis alone gives hairline bars.
                        RectangleMark(xStart: .value("Rounds", Double(k) - 0.4), xEnd: .value("Rounds", Double(k) + 0.4),
                                      yStart: .value("Games", 0), yEnd: .value("Games", v))
                            .foregroundStyle(Theme.accent)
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
                            HStack { Dot(color: Theme.color(s.factions[f])); Text(label(f)) }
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
                        Text((holders.map { "\(label($0)) \(pct(result.continentHolds[c][$0]))" } + ["contested \(pct(split))"]).joined(separator: " · "))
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
                HStack(spacing: 5) { Dot(color: Theme.color(s.factions[f])); Text(label(f)).font(.caption).foregroundStyle(Theme.text) }
            }
        }
    }
}
