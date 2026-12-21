import SwiftUI
import AIRaceCore

/// Scenario editor: drag territories and labels, draw borders, add territories, and edit every field.
struct EditorView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let original: Scenario
    /// Called when saving made a new scenario (a built-in is saved as a copy), with the copy's id.
    var onSaveAs: (String) -> Void = { _ in }

    enum Tool: String, CaseIterable { case select = "Select", move = "Move", link = "Borders", add = "Add" }
    enum Pane: String, CaseIterable { case scenario = "Scenario", territory = "Territory", players = "Players", continents = "Continents", check = "Check" }

    @State private var draft: Scenario
    @State private var saved: Scenario
    @State private var tool = Tool.select
    @State private var pane = Pane.territory
    @State private var selected: String?
    @State private var linkFrom: String?
    @State private var history: [Scenario] = []
    @State private var lastPush = Date.distantPast
    @State private var undoing = false
    /// Set by `edit`: the next draft change is a discrete edit, its own undo step.
    @State private var discrete = false
    #if os(iOS)
    @State private var showInspector = UIDevice.current.userInterfaceIdiom == .pad
    #else
    @State private var showInspector = true
    #endif
    @State private var confirmLeave = false

    init(original: Scenario, onSaveAs: @escaping (String) -> Void = { _ in }) {
        self.original = original
        self.onSaveAs = onSaveAs
        _draft = State(initialValue: original)
        _saved = State(initialValue: original)
    }

    private var dirty: Bool { draft != saved }
    private var problems: [String] { draft.validate() }

    var body: some View {
        VStack(spacing: 8) {
            Picker("Tool", selection: $tool) { ForEach(Tool.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).frame(maxWidth: 460)
            Text(hint).font(.caption).foregroundStyle(Theme.muted)
            ZoomableBoard(scenario: draft, marks: marks, onTap: { tap($0, $1) }, onDrag: dragHandler, onDragEnd: { checkpoint() })
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.page)
        .navigationTitle(draft.name + (dirty ? " (edited)" : ""))
        .navigationBarBackButtonHidden(dirty)
        .toolbar {
            ToolbarItemGroup {
                if dirty { Button("Discard", role: .destructive) { confirmLeave = true } }
                Button { undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .disabled(history.isEmpty).keyboardShortcut("z", modifiers: .command)
                Button { save() } label: { Label("Save", systemImage: "square.and.arrow.down.on.square") }
                    .disabled(!dirty).keyboardShortcut("s", modifiers: .command)
                Button { showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
            }
        }
        .inspector(isPresented: $showInspector) {
            VStack(spacing: 0) {
                Picker("Pane", selection: $pane) { ForEach(Pane.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.menu).padding(8)
                Form { inspector }.formStyle(.grouped)
            }
            .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
            .presentationDetents([.medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        // Continuous edits (typing, dragging, a stepper held down) coalesce into one undo step;
        // `checkpoint()` makes the next change start a new one.
        .onChange(of: draft) { old, _ in
            if undoing { undoing = false; return }
            if discrete || Date().timeIntervalSince(lastPush) > 0.6 { history.append(old); if history.count > 200 { history.removeFirst() } }
            // After a discrete edit the next change starts a new step, however soon it comes.
            lastPush = discrete ? .distantPast : Date()
            discrete = false
        }
        .onChange(of: tool) { _, _ in linkFrom = nil; checkpoint() }
        // Renaming the selected territory's id moves the selection with it; that is still the same edit, not a new step.
        .onChange(of: selected) { old, new in
            let renamed = old.map { draft.territory($0) == nil } == true && new.map { draft.territory($0) != nil } == true
            if !renamed { checkpoint() }
        }
        .onChange(of: pane) { _, _ in checkpoint() }
        .onChange(of: dirty, initial: true) { _, d in library.unsavedEdits = d }
        .onDisappear { library.unsavedEdits = false }
        .confirmationDialog("Discard your unsaved changes?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { draft = saved; library.unsavedEdits = false; dismiss() }
        }
    }

    // MARK: Board interaction

    private var hint: String {
        switch tool {
        case .select: "Tap a territory to edit it."
        case .move: "Drag territories or continent labels to move them."
        case .link: linkFrom.map { "Tap another territory to add or remove a border with \(draft.territory($0)?.name ?? $0)." } ?? "Tap a territory, then another, to add or remove the border between them."
        case .add: "Tap empty space to add a territory there."
        }
    }

    private var marks: [String: Mark] {
        var m: [String: Mark] = [:]
        if let s = selected { m[s] = .selected }
        if tool == .link, let a = linkFrom {
            m[a] = .selected
            for l in draft.links where l.touches(a) { m[l.a == a ? l.b : l.a] = .target }
        }
        return m
    }

    private func tap(_ id: String?, _ p: CGPoint) {
        switch tool {
        case .select, .move:
            selected = id
            if id != nil { pane = .territory; showInspector = true }
        case .link:
            guard let id else { linkFrom = nil; return }
            if let a = linkFrom, a != id { edit { draft.toggleLink(a, id) }; linkFrom = nil } else { linkFrom = id }
        case .add:
            if let id { selected = id; pane = .territory; return }
            let near = draft.territories.min { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) }
            var new = ""
            edit {
                var d = draft
                new = d.addTerritory(x: p.x.rounded(), y: p.y.rounded())
                if let near, let i = d.territories.firstIndex(where: { $0.id == new }) { d.territories[i].continent = near.continent }
                draft = d
            }
            selected = new
            pane = .territory
        }
    }

    private var dragHandler: ((String, CGPoint) -> Void)? {
        guard tool == .move else { return nil }
        return { drag($0, $1) }
    }

    private func drag(_ id: String, _ p: CGPoint) {
        if id.hasPrefix("label:"), let i = draft.continents.firstIndex(where: { "label:\($0.id)" == id }) {
            draft.continents[i].labelX = p.x.rounded(); draft.continents[i].labelY = p.y.rounded()
        } else if let i = draft.territories.firstIndex(where: { $0.id == id }) {
            draft.territories[i].x = p.x.rounded(); draft.territories[i].y = p.y.rounded()
            selected = id
        }
    }

    /// Ends the current undo group, so the next change is undone on its own.
    private func checkpoint() { lastPush = .distantPast }

    /// A discrete edit (a button or tool tap): always its own undo step, never merged with typing just before or after.
    /// The undo entry is pushed in `onChange(of: draft)`, which runs after this returns.
    private func edit(_ change: () -> Void) {
        let before = draft
        discrete = true
        change()
        if draft == before { discrete = false }
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        undoing = true
        draft = last
        if let s = selected, draft.territory(s) == nil { selected = nil }
    }

    private func save() {
        guard let id = library.save(draft) else { return }
        let copied = id != draft.id
        if copied { draft.id = id }
        saved = draft
        library.unsavedEdits = false
        if copied { onSaveAs(id) }
    }

    // MARK: Inspector

    @ViewBuilder private var inspector: some View {
        switch pane {
        case .scenario: scenarioPane
        case .territory: territoryPane
        case .players: playersPane
        case .continents: continentsPane
        case .check: checkPane
        }
    }

    @ViewBuilder private var scenarioPane: some View {
        Section("Scenario") {
            TextField("Name", text: $draft.name)
            TextField("Date", text: $draft.date)
            TextField("Summary", text: $draft.summary, axis: .vertical).lineLimit(3...8)
        }
        Section("How the game ends") {
            optionalStepper("Territory goal", $draft.territoryGoal, range: 1...max(1, draft.territories.count), default: max(1, draft.territories.count * 2 / 3))
            optionalStepper("Round limit", $draft.turnLimit, range: 1...500, default: 30)
            Text("With neither, a game ends when one player is left. Neutrals never need to be beaten.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Strategies") {
            LabeledContent("Edge per point") {
                Stepper("\(Int((draft.strategyEdge * 100).rounded()))%",
                        value: Binding(get: { Int((draft.strategyEdge * 100).rounded()) }, set: { v in edit { draft.strategyEdge = Double(v) / 100 } }),
                        in: 0...50, step: 5)
            }
            Text("Each strategy point is this chance to add 1 to the top die. Closed weights and Seeks capture help defense; Open weights and Fights capture help attacks. Set each player's strategy under Players.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Counts") {
            LabeledContent("Territories", value: "\(draft.territories.count)")
            LabeledContent("Borders", value: "\(draft.links.count)")
            LabeledContent("Armies on the board", value: "\(draft.territories.reduce(0) { $0 + $1.armies })")
        }
    }

    private func optionalStepper(_ title: String, _ value: Binding<Int?>, range: ClosedRange<Int>, default d: Int) -> some View {
        VStack(alignment: .leading) {
            Toggle(title, isOn: Binding(get: { value.wrappedValue != nil }, set: { value.wrappedValue = $0 ? d : nil }))
            if let v = value.wrappedValue {
                Stepper("\(v)", value: Binding(get: { v }, set: { value.wrappedValue = $0 }), in: range)
            }
        }
    }

    @ViewBuilder private var territoryPane: some View {
        if let id = selected, let i = draft.territories.firstIndex(where: { $0.id == id }) {
            let t = $draft.territories[i]
            Section("Territory") {
                TextField("Name", text: t.name)
                IDField(id: id, taken: Set(draft.territories.map(\.id))) { new in if draft.renameTerritoryID(id, to: new) { selected = new } }
                Picker("Continent", selection: t.continent) { ForEach(draft.continents) { Text($0.name).tag($0.id) } }
                Picker("Held by", selection: t.owner) {
                    ForEach(draft.factions) { f in Text(f.name).tag(f.id) }
                }
                Stepper("Armies: \(t.wrappedValue.armies)", value: t.armies, in: 1...999)
                TextField("Brand (shown under the name)", text: Binding(get: { t.wrappedValue.brand ?? "" }, set: { t.wrappedValue.brand = $0.isEmpty ? nil : $0 }))
                TextField("What it stands for", text: Binding(get: { t.wrappedValue.detail ?? "" }, set: { t.wrappedValue.detail = $0.isEmpty ? nil : $0 }))
                Picker("Card", selection: t.card) { ForEach(CardKind.allCases.filter { $0 != .wild }, id: \.self) { Text($0.title).tag($0) } }
                LabeledContent("Position", value: "\(Int(t.wrappedValue.x)), \(Int(t.wrappedValue.y))")
            }
            Section("Borders") {
                let ns = draft.links.filter { $0.touches(id) }.map { $0.a == id ? $0.b : $0.a }
                if ns.isEmpty { Text("No borders yet. Use the Borders tool.").foregroundStyle(.secondary) }
                ForEach(ns, id: \.self) { n in
                    HStack {
                        Text(draft.territory(n)?.name ?? n)
                        Spacer()
                        Button("Remove", role: .destructive) { edit { draft.toggleLink(id, n) } }.buttonStyle(.borderless)
                    }
                }
            }
            Section {
                Button("Delete territory", role: .destructive) { edit { draft.removeTerritory(id) }; selected = nil }
            }
        } else {
            Text("Select a territory on the board, or use the Add tool to place a new one.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var playersPane: some View {
        ForEach($draft.factions) { $f in
            Section {
                HStack {
                    ColorPicker("Colour", selection: Binding(get: { Color(hex: f.color) }, set: { f.color = $0.hex }), supportsOpacity: false).labelsHidden()
                    TextField("Name", text: $f.name)
                }
                TextField("Short name", text: $f.shortName)
                Toggle("Neutral (only defends)", isOn: $f.isNeutral)
                LabeledContent("Holds", value: "\(draft.territories.filter { $0.owner == f.id }.count) territories")
                if !f.isNeutral {
                    Picker("Weights", selection: Binding(get: { f.weights }, set: { w in edit { f.weights = w } })) {
                        ForEach(Weights.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Regulation", selection: Binding(get: { f.regulation }, set: { r in edit { f.regulation = r } })) {
                        ForEach(Regulation.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Text(StrategyCell.edgeText(attack: f.attackPoints, defense: f.defensePoints)).font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup("Dispositions (\(draft.relations.filter { $0.touches(f.id) }.count) set)") {
                    ForEach(draft.factions.filter { $0.id != f.id }) { other in
                        Picker(other.name, selection: Binding(get: { draft.disposition(f.id, other.id) },
                                                              set: { d in edit { draft.setDisposition(f.id, other.id, d) } })) {
                            ForEach(Disposition.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                }
                if draft.factions.count > 1 {
                    Menu("Delete, giving its territories to…") {
                        ForEach(draft.factions.filter { $0.id != f.id }) { heir in
                            Button(heir.name) { let id = f.id; DispatchQueue.main.async { edit { draft.removeFaction(id, heir: heir.id) } } }
                        }
                    }
                }
            }
        }
        Section { Button("Add player") { edit { draft.addFaction() } } }
    }

    @ViewBuilder private var continentsPane: some View {
        ForEach($draft.continents) { $c in
            Section {
                TextField("Name", text: $c.name)
                TextField("What it represents", text: $c.subtitle)
                Stepper("Monopoly bonus: +\(c.bonus)", value: $c.bonus, in: 0...50)
                LabeledContent("Territories", value: "\(draft.territories.filter { $0.continent == c.id }.count)")
                if draft.continents.count > 1 {
                    Menu("Delete, moving its territories to…") {
                        ForEach(draft.continents.filter { $0.id != c.id }) { heir in
                            Button(heir.name) { let id = c.id; DispatchQueue.main.async { edit { draft.removeContinent(id, heir: heir.id) } } }
                        }
                    }
                }
            }
        }
        Section { Button("Add continent") { edit { draft.addContinent() } } }
    }

    @ViewBuilder private var checkPane: some View {
        Section("Check") {
            if problems.isEmpty {
                Label("Ready to play and simulate.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
        }
    }
}

/// Edits a territory id. Each valid, unused id is applied as you type; an empty or taken one is shown as a problem
/// and not applied, and leaving the field puts the current id back.
private struct IDField: View {
    let id: String
    let taken: Set<String>
    let commit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    private var candidate: String { text.trimmingCharacters(in: .whitespaces) }
    private var problem: String? {
        if candidate.isEmpty { return "An id can't be empty." }
        if candidate != id && taken.contains(candidate) { return "Another territory already uses “\(candidate)”." }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("ID", text: $text)
                .focused($focused)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .onAppear { text = id }
                .onChange(of: id) { _, new in if candidate != new { text = new } }
                .onChange(of: text) { _, _ in if problem == nil && candidate != id { commit(candidate) } }
                .onChange(of: focused) { _, f in if !f && problem != nil { text = id } }
            if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
        }
    }
}
