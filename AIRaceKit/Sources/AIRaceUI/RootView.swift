import SwiftUI
import UniformTypeIdentifiers
import AIRaceCore

enum Route: Hashable {
    case setup(String), game, simulate(String), edit(String)
}

/// The app's whole interface: scenario list on the side, the chosen scenario and its modes in the detail.
public struct RootView: View {
    @State private var library = Library()
    @State private var selection: String? = "cash"
    @State private var path: [Route] = []
    @State private var importing = false
    @State private var pending: Route?

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if library.game != nil {
                    Section("Game in progress") {
                        Label("Resume game", systemImage: "play.circle").tag("__game__")
                    }
                }
                Section("Scenarios from the PDF") {
                    ForEach(library.builtIns) { row($0) }
                }
                Section("My scenarios") {
                    if library.mine.isEmpty { Text("Duplicate or import a scenario to edit it.").font(.footnote).foregroundStyle(.secondary) }
                    ForEach(library.mine) { row($0) }
                }
            }
            .navigationTitle("AI Race Board")
            .toolbar {
                Button { importing = true } label: { Label("Import scenario", systemImage: "square.and.arrow.down") }
            }
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            #endif
        } detail: {
            NavigationStack(path: $path) {
                detailRoot
                    .navigationDestination(for: Route.self) { destination($0) }
            }
        }
        .environment(library)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onChange(of: selection) { _, new in
            path = pending.map { [$0] } ?? (new == "__game__" ? [.game] : [])
            pending = nil
        }
        .onChange(of: library.game == nil) { _, gone in
            guard gone else { return }
            if selection == "__game__" { go("cash") } else { path.removeAll { $0 == .game } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            if case let .success(url) = r, let id = library.importScenario(from: url) { go(id) }
        }
        .alert("AI Race Board", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
            Button("OK") { library.error = nil }
        } message: { Text(library.error ?? "") }
    }

    private func row(_ s: Scenario) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(s.name)
            Text(s.date).font(.caption).foregroundStyle(.secondary)
        }
        .tag(s.id)
    }

    /// Selects a sidebar row and optionally opens a mode on it in one step.
    private func go(_ id: String?, _ route: Route? = nil) {
        if id == selection { path = route.map { [$0] } ?? [] } else { pending = route; selection = id }
    }

    @ViewBuilder private var detailRoot: some View {
        if selection == "__game__" {
            ContentUnavailableView("Game in progress", systemImage: "play.circle", description: Text("Open the game from the sidebar."))
        } else if let s = library.scenario(selection) {
            ScenarioDetail(scenario: s, path: $path, go: go)
        } else {
            ContentUnavailableView("Pick a scenario", systemImage: "map", description: Text("Choose a board from the sidebar."))
        }
    }

    @ViewBuilder private func destination(_ r: Route) -> some View {
        switch r {
        case let .setup(id):
            if let s = library.scenario(id) { GameSetupView(scenario: s) { path = [.game] } }
        case .game:
            if let g = library.game { GameView(game: g) } else { ContentUnavailableView("No game", systemImage: "xmark.circle") }
        case let .simulate(id):
            if let s = library.scenario(id) { SimulationView(scenario: s) }
        case let .edit(id):
            if let s = library.scenario(id) { EditorView(original: s) }
        }
    }
}

/// A scenario's tracker view with the actions to play, simulate, edit and export it.
struct ScenarioDetail: View {
    @Environment(Library.self) private var library
    let scenario: Scenario
    @Binding var path: [Route]
    let go: (String?, Route?) -> Void
    @State private var exportImages = false
    @State private var exportJSON = false
    @State private var confirmDelete = false

    var body: some View {
        ScenarioOverview(scenario: scenario)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.background)
            .navigationTitle(scenario.name)
            .toolbar {
                ToolbarItemGroup {
                    Button { path.append(.setup(scenario.id)) } label: { Label("Play", systemImage: "play.fill") }
                    Button { path.append(.simulate(scenario.id)) } label: { Label("Simulate", systemImage: "chart.bar.xaxis") }
                    Button { edit() } label: { Label("Edit", systemImage: "pencil") }
                    Menu {
                        Button("Duplicate") { go(library.duplicate(scenario), nil) }
                        Button("Export scenario JSON…") { exportJSON = true }
                        Button("Export images…") { exportImages = true }
                        if !library.isBuiltIn(scenario) { Button("Delete…", role: .destructive) { confirmDelete = true } }
                    } label: { Label("More", systemImage: "ellipsis.circle") }
                }
            }
            // One exporter per view: SwiftUI presents only one fileExporter attached to the same view.
            .background(Color.clear.fileExporter(isPresented: $exportJSON, document: Exporter.json(scenario), contentType: .json,
                                                 defaultFilename: Scenario.makeID(scenario.name, taken: [String]())) { _ in })
            .background(Color.clear.fileExporter(isPresented: $exportImages, documents: exportImages ? Exporter.images(scenario) : [],
                                                 contentType: .png) { _ in })
            .confirmationDialog("Delete \(scenario.name)? This can't be undone.", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { library.delete(scenario.id); go("cash", nil) }
            }
    }

    /// Built-ins are read-only: editing one edits a new copy.
    private func edit() {
        if library.isBuiltIn(scenario), let id = library.duplicate(scenario) {
            go(id, .edit(id))
        } else {
            path.append(.edit(scenario.id))
        }
    }
}
