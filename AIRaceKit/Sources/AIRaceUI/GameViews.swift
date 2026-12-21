import SwiftUI
import AIRaceCore

/// Choose human or computer for each faction, then start.
struct GameSetupView: View {
    @Environment(Library.self) private var library
    let scenario: Scenario
    let onStart: () -> Void
    @State private var setup: [PlayerSetup] = []
    @State private var shuffle = false
    @State private var dispositions = true
    @State private var strategies = true
    @State private var seed = String(UInt64.random(in: 1...999_999))

    private var players: [Faction] {
        scenario.factions.filter { f in !f.isNeutral && scenario.territories.contains { $0.owner == f.id } }
    }

    var body: some View {
        Form {
            Section {
                Text(scenario.summary).foregroundStyle(.secondary)
                if let g = scenario.territoryGoal { LabeledContent("Win at", value: "\(g) territories") }
                LabeledContent("Round limit", value: scenario.turnLimit.map(String.init) ?? "None: play to the last player")
            }
            Section("Players, in turn order") {
                ForEach($setup, id: \.factionID) { $p in
                    let f = scenario.faction(p.factionID)
                    VStack(alignment: .leading) {
                        HStack {
                            Dot(color: Theme.color(f))
                            Text(f?.name ?? p.factionID)
                            Spacer()
                            Picker("Controller", selection: $p.controller) {
                                Text("Human").tag(Controller.human); Text("Computer").tag(Controller.computer)
                            }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                        }
                        if p.controller == .computer {
                            AggressionSlider(value: $p.aggression)
                        }
                    }
                }
                HStack {
                    Button("All computer") { for i in setup.indices { setup[i].controller = .computer } }
                    Button("All human") { for i in setup.indices { setup[i].controller = .human } }
                }
            }
            Section("Options") {
                Toggle("Shuffle turn order", isOn: $shuffle)
                if !scenario.relations.isEmpty {
                    Toggle(isOn: $dispositions) {
                        Text("Use dispositions")
                        Text("Off: every pair plays as Competitors, with no alliances.")
                    }
                }
                if scenario.hasStrategies {
                    Toggle(isOn: $strategies) {
                        Text("Use strategies")
                        Text("Off: no player gets an edge on the dice.")
                    }
                }
                LabeledContent("Dice seed") {
                    TextField("Dice seed", text: $seed)
                        .multilineTextAlignment(.trailing)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                }
            }
            Section {
                Button {
                    let played = SimulationConfig(useDispositions: dispositions, useStrategies: strategies).applied(to: scenario)
                    library.startGame(played, setup: setup, seed: UInt64(seed) ?? 1, shuffle: shuffle)
                    onStart()
                } label: { Label("Start game", systemImage: "play.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .disabled(!scenario.validate().isEmpty)
                if !scenario.validate().isEmpty { Text("Fix this scenario in the editor first.").foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("New game: \(scenario.name)")
        .onAppear {
            if setup.isEmpty {
                setup = players.enumerated().map { i, f in PlayerSetup(factionID: f.id, controller: i == 0 ? .human : .computer) }
            }
        }
    }
}

struct AggressionSlider: View {
    @Binding var value: Double
    var body: some View {
        HStack {
            Text("Cautious").font(.caption).foregroundStyle(.secondary)
            Slider(value: $value, in: 0...1)
            Text("Aggressive").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The game table: board plus the turn panel.
struct GameView: View {
    @Environment(Library.self) private var library
    @Bindable var game: GameController
    @State private var overview = false
    @State private var confirmAbandon = false

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 820
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                ZoomableBoard(scenario: game.board, marks: game.marks) { id, _ in game.tap(id) }
                    .padding(8)
                ScrollView { TurnPanel(game: game).padding() }
                    .frame(width: wide ? 340 : nil)
                    .background(Theme.panel)
            }
        }
        .background(Theme.page)
        .navigationTitle("Round \(game.state.round)")
        .toolbar {
            ToolbarItemGroup {
                Button { overview = true } label: { Label("Standings", systemImage: "list.number") }
                Button(role: .destructive) { confirmAbandon = true } label: { Label("Abandon game", systemImage: "xmark.circle") }
            }
        }
        .sheet(isPresented: $overview) {
            NavigationStack {
                ScenarioOverview(scenario: game.board).padding().background(Theme.page)
                    .toolbar { Button("Done") { overview = false } }
            }
            #if os(macOS)
            .frame(minWidth: 700, minHeight: 600)
            #endif
        }
        .confirmationDialog("Abandon this game? The saved game is deleted.", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("Abandon game", role: .destructive) { library.abandonGame() }
        }
    }
}

struct TurnPanel: View {
    @Environment(Library.self) private var library
    @Bindable var game: GameController
    private var s: GameState { game.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let m = game.message { Text(m).font(.callout).foregroundStyle(Theme.accent) }
            if s.isOver { gameOver } else if game.isHumanTurn { controls } else { computerControls }
            if let b = game.lastBattle { BattleView(battle: b, game: game) }
            Divider()
            scores
            Divider()
            log
        }
        .foregroundStyle(Theme.text)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(text: "Round \(s.round) · \(phaseName)")
            HStack {
                Dot(color: Theme.color(s.scenario.factions[s.faction]), size: 14)
                Text(s.scenario.factions[s.faction].shortName).font(.title3.bold()).lineLimit(1)
                Text(s.player.controller == .human ? "Human" : "Computer").font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    private var phaseName: String {
        switch s.phase {
        case .reinforce: "Reinforce"
        case .attack: "Attack"
        case .occupy: "Move in"
        case .fortify: "Fortify"
        case .over: "Game over"
        }
    }

    @ViewBuilder private var controls: some View {
        switch s.phase {
        case .reinforce:
            Text("\(s.reinforcements) armies to place. Tap your territories to add one at a time.").font(.callout)
            if let t = game.selected, s.reinforcements > 0 {
                Button("Place all \(s.reinforcements) on \(game.name(t))") { game.placeAll() }.buttonStyle(.borderedProminent)
            }
            cards
        case .attack:
            if let f = game.selected, let t = game.target {
                Text("\(game.name(f)) (\(s.armies[f])) attacks \(game.name(t)) (\(s.armies[t]))").font(.callout)
                Picker("Dice", selection: $game.dice) {
                    ForEach(1...max(1, min(3, s.armies[f] - 1)), id: \.self) { Text($0 == 1 ? "1 die" : "\($0) dice").tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    Button("Roll") { game.roll() }.buttonStyle(.borderedProminent)
                    Button("Blitz") { game.blitz() }
                    Button("Cancel") { game.target = nil }
                }
            } else if let f = game.selected {
                Text("Attack from \(game.name(f)): tap a highlighted neighbour.").font(.callout)
            } else {
                Text("Tap one of your territories with two or more armies, then a neighbour to attack.").font(.callout)
            }
            Button("End attacks") { game.endAttack() }
        case let .occupy(from, to, minimum):
            Text("You took \(game.name(to)). Move armies in from \(game.name(from)).").font(.callout)
            countPicker(range: minimum...max(minimum, s.armies[from] - 1))
            Button("Move \(game.moveCount) in") { game.occupy() }.buttonStyle(.borderedProminent)
        case .fortify:
            if let f = game.selected, let t = game.target {
                Text("Move from \(game.name(f)) to \(game.name(t))").font(.callout)
                countPicker(range: 1...max(1, s.armies[f] - 1))
                HStack {
                    Button("Move and end turn") { game.fortify() }.buttonStyle(.borderedProminent)
                    Button("Cancel") { game.target = nil }
                }
            } else {
                Text("One move: tap a territory, then a highlighted one connected through your own or your allies’ territory.").font(.callout)
            }
            Button("End turn") { game.endTurn() }
        case .over:
            EmptyView()
        }
    }

    private func countPicker(range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading) {
            Stepper("\(game.moveCount) armies", value: $game.moveCount, in: range)
            if range.count > 1 {
                Slider(value: Binding(get: { Double(game.moveCount) }, set: { game.moveCount = Int($0.rounded()) }),
                       in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
            }
        }
        .onAppear { game.moveCount = min(max(game.moveCount, range.lowerBound), range.upperBound) }
    }

    @ViewBuilder private var cards: some View {
        let hand = s.player.cards
        if !hand.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Cards · next set pays \(GameState.tradeValue(s.tradeCount))")
                FlowLayout(spacing: 6) {
                    ForEach(Array(hand.enumerated()), id: \.offset) { _, c in
                        Text(c.territory.map { "\(c.kind.title) · \(game.name($0))" } ?? c.kind.title)
                            .font(.caption).padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Theme.hull, in: Capsule())
                    }
                }
                if s.mustTrade { Text("Five or more cards: you must trade a set.").font(.caption).foregroundStyle(Theme.accent) }
                // Every distinct trade, those that earn +2 on a territory you hold first.
                ForEach(s.tradeOptions(), id: \.self) { set in
                    Button(tradeLabel(set)) { game.trade(set) }
                }
            }
        }
    }

    private func tradeLabel(_ set: [Int]) -> String {
        let kinds = set.map { s.player.cards[$0].kind.title }.joined(separator: " + ")
        return "Trade " + kinds + (s.tradeBonus(set).map { " (+2 on \(game.name($0)))" } ?? "")
    }

    private var computerControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(game.paused ? "Paused." : "The computer is playing…").font(.callout)
            Picker("Pace", selection: $game.pace) {
                Text("Slow").tag(0.8); Text("Normal").tag(0.25); Text("Fast").tag(0.05); Text("Instant").tag(0.0)
            }
            .pickerStyle(.segmented)
            Toggle("Pause", isOn: $game.paused)
        }
    }

    private var gameOver: some View {
        VStack(alignment: .leading, spacing: 8) {
            let w = s.scenario.factions[s.winner ?? 0]
            HStack { Dot(color: Theme.color(w), size: 16); Text("\(w.name) wins").font(.title2.bold()) }
            Text(outcomeText).foregroundStyle(Theme.muted)
            Button("Close game") { library.abandonGame() }.buttonStyle(.borderedProminent)
        }
    }

    private var outcomeText: String {
        switch s.outcome {
        case .elimination: "Every rival was eliminated."
        case .territoryGoal: "Reached the territory goal."
        default: "Led when the round limit was reached."
        }
    }

    private var scores: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: "Players")
            ForEach(s.players, id: \.faction) { p in
                let f = s.scenario.factions[p.faction]
                HStack {
                    Dot(color: Theme.color(f))
                    Text(f.shortName).strikethrough(!p.alive)
                    Spacer()
                    Text("\(s.held(by: p.faction)) terr · \(s.armies(of: p.faction)) armies · \(p.cards.count) cards")
                        .font(.caption).monospacedDigit().foregroundStyle(Theme.muted)
                }
                .opacity(p.alive ? 1 : 0.45)
            }
        }
    }

    private var log: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(text: "Log")
            ForEach(s.log.suffix(40).reversed()) { e in
                Text("R\(e.round) · \(e.text)").font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }
}

struct BattleView: View {
    let battle: Battle
    let game: GameController
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: "Last roll: \(game.name(battle.from)) → \(game.name(battle.to))")
            HStack {
                Text("Attack").frame(width: 60, alignment: .leading)
                ForEach(Array(battle.attack.enumerated()), id: \.offset) { Die(value: $1, attack: true) }
                EdgeMark(points: battle.attackEdge)
            }
            HStack {
                Text("Defend").frame(width: 60, alignment: .leading)
                ForEach(Array(battle.defend.enumerated()), id: \.offset) { Die(value: $1, attack: false) }
                EdgeMark(points: battle.defendEdge)
            }
            Text("Attacker lost \(battle.attackerLost), defender lost \(battle.defenderLost)\(battle.conquered ? ": taken." : ".")")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .font(.callout)
    }
}

struct Die: View {
    let value: Int
    let attack: Bool
    var body: some View {
        Image(systemName: "die.face.\(value).fill").font(.title2)
            .foregroundStyle(attack ? Color(hex: "#C93A48") : Color(hex: "#ECEFF3"))
            .accessibilityLabel("\(attack ? "Attack" : "Defence") die \(value)")
    }
}

/// "+1 edge" beside dice that a strategy raised.
struct EdgeMark: View {
    let points: Int
    var body: some View {
        if points > 0 {
            Text("+\(points) edge").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                .help("A strategy added \(points) to the top die.")
        }
    }
}
