import SwiftUI
import AIRaceCore

/// App-wide state: built-in and user scenarios, plus the game in progress.
@MainActor @Observable
final class Library {
    let store: ScenarioStore
    private(set) var builtIns = ScenarioStore.builtIns()
    private(set) var mine: [Scenario] = []
    var game: GameController?
    var error: String?
    /// Set by the editor while it has unsaved changes, so leaving it can ask first.
    var unsavedEdits = false
    /// Autosave slot for the game in progress; nil turns autosave off (tests).
    let saveURL: URL?

    init(store: ScenarioStore = ScenarioStore(), saveURL: URL? = GameSave.url) {
        self.store = store
        self.saveURL = saveURL
        mine = store.load()
        if let saveURL, let saved = GameSave.read(from: saveURL) { game = GameController(saved, saveURL: saveURL) }
    }

    var all: [Scenario] { builtIns + mine }
    func scenario(_ id: String?) -> Scenario? { all.first { $0.id == id } }
    func isBuiltIn(_ s: Scenario) -> Bool { ScenarioStore.isBuiltIn(s.id) }

    /// Saves a user scenario. A built-in is never overwritten: it is saved as a copy, whose id is returned.
    @discardableResult
    func save(_ s: Scenario) -> String? {
        var s = s
        if isBuiltIn(s) { s = s.duplicated(name: s.name) }
        do {
            try store.save(s)
            mine.removeAll { $0.id == s.id }
            mine.append(s)
            mine.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return s.id
        } catch { self.error = error.localizedDescription; return nil }
    }

    func duplicate(_ s: Scenario) -> String? { save(s.duplicated()) }

    func delete(_ id: String) {
        guard !ScenarioStore.isBuiltIn(id) else { return }
        do { try store.delete(id); mine.removeAll { $0.id == id } } catch { self.error = error.localizedDescription }
    }

    /// Imports scenario JSON. Clashing or unsafe ids get a fresh one, so nothing is overwritten.
    func importScenario(from url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            var s = try ScenarioStore.decode(Data(contentsOf: url))
            if scenario(s.id) != nil || !ScenarioStore.isSafeID(s.id) { s = s.duplicated(name: s.name) }
            let problems = s.validate()
            if !problems.isEmpty { error = "Imported, with problems to fix in the editor: " + problems.joined(separator: " ") }
            return save(s)
        } catch { self.error = "That file isn't a scenario: \(error.localizedDescription)"; return nil }
    }

    /// Shows a save-panel failure; a cancelled panel is not an error.
    func report<T>(_ r: Result<T, Error>) {
        if case let .failure(e) = r, (e as? CocoaError)?.code != .userCancelled { error = "Couldn't save the file: \(e.localizedDescription)" }
    }

    func startGame(_ s: Scenario, setup: [PlayerSetup], seed: UInt64, shuffle: Bool) {
        game?.stop()
        game = GameController(GameState(scenario: s, setup: setup, seed: seed, shuffleOrder: shuffle), saveURL: saveURL)
        game?.save()
    }

    func abandonGame() {
        game?.stop()
        game = nil
        if let saveURL { GameSave.clear(at: saveURL) }
    }
}
