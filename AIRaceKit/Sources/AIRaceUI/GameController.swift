import SwiftUI
import AIRaceCore

/// Drives a game for the UI: turns taps into moves, runs computer turns with a visible pace, autosaves.
@MainActor @Observable
final class GameController {
    private(set) var state: GameState
    var selected: Int?
    var target: Int?
    var dice = 3
    var moveCount = 1
    var lastBattle: Battle?
    var message: String?
    /// Seconds between computer moves; 0 plays computer turns instantly.
    var pace = 0.25
    var paused = false { didSet { if !paused { runComputer() } } }
    private var task: Task<Void, Never>?
    /// Where autosaves go; nil turns autosave off (tests).
    let saveURL: URL?

    init(_ state: GameState, saveURL: URL? = GameSave.url) {
        self.state = state
        self.saveURL = saveURL
        runComputer()
    }

    var board: Scenario { state.currentScenario }
    var isHumanTurn: Bool { !state.isOver && state.player.controller == .human }

    func name(_ t: Int) -> String { state.scenario.territories[t].name }

    // MARK: Board marks

    var marks: [String: Mark] {
        let ids = state.scenario.territories.map(\.id)
        var m: [String: Mark] = [:]
        if let s = selected { m[ids[s]] = .selected }
        if let t = target { m[ids[t]] = .selected }
        guard isHumanTurn else { return m }
        switch state.phase {
        case .attack:
            if let s = selected, target == nil {
                for n in state.board.adjacency[s] where state.owner[n] != state.faction { m[ids[n]] = .target }
            }
        case .fortify:
            if let s = selected, target == nil {
                for t in state.owner.indices where t != s && state.connected(s, t) { m[ids[t]] = .target }
            }
        case let .occupy(from, to, _):
            m[ids[from]] = .selected; m[ids[to]] = .selected
        default: break
        }
        return m
    }

    // MARK: Taps

    func tap(_ id: String?) {
        guard isHumanTurn, let id, let t = state.board.territoryIndex[id] else { return }
        let mine = state.owner[t] == state.faction
        switch state.phase {
        case .reinforce:
            guard mine else { return say("Place armies on your own territory.") }
            selected = t
            act { try $0.place(t, 1) }
        case .attack:
            if mine { selected = state.armies[t] > 1 ? t : nil; target = nil
                if state.armies[t] < 2 { say("\(name(t)) needs two armies to attack.") } }
            else if let s = selected, state.board.adjacent(s, t) { target = t; dice = min(3, state.armies[s] - 1) }
            else { say("Pick one of your territories with two or more armies, then a neighbour to attack.") }
        case .fortify:
            if let s = selected, target == nil, mine, t != s, state.connected(s, t) { target = t; moveCount = state.armies[s] - 1 }
            else if mine { selected = state.armies[t] > 1 ? t : nil; target = nil }
        default: break
        }
    }

    // MARK: Actions

    func placeAll() { if let s = selected { act { [n = state.reinforcements] in try $0.place(s, n) } } }

    func trade(_ set: [Int]) { act { try $0.trade(set) } }

    func roll() {
        guard let s = selected, let t = target else { return }
        act { g in lastBattle = try g.attack(from: s, to: t, dice: dice) }
        afterBattle(s)
    }

    func blitz() {
        guard let s = selected, let t = target else { return }
        act { g in lastBattle = try g.blitz(from: s, to: t).last }
        afterBattle(s)
    }

    private func afterBattle(_ s: Int) {
        if case let .occupy(from, _, _) = state.phase { moveCount = state.armies[from] - 1; return }
        if state.armies[s] < 2 { selected = nil; target = nil } else { dice = min(dice, state.armies[s] - 1) }
    }

    func occupy() { act { [n = moveCount] in try $0.occupy(n) }; target = nil; selected = nil }
    func endAttack() { act { try $0.endAttack() }; selected = nil; target = nil }
    func fortify() {
        guard let s = selected, let t = target else { return }
        act { [n = moveCount] in try $0.fortify(from: s, to: t, count: n) }
    }
    func endTurn() { act { try $0.endTurn() } }

    private func act(_ body: (inout GameState) throws -> Void) {
        let turn = (state.round, state.current)
        do { try body(&state); message = nil } catch { say(error.localizedDescription) }
        if state.isOver || turn != (state.round, state.current) { selected = nil; target = nil; lastBattle = nil }
        save()
        runComputer()
    }

    private func say(_ s: String) { message = s }

    // MARK: Computer turns

    func runComputer() {
        guard task == nil, !paused, !state.isOver, state.player.controller == .computer else { return }
        task = Task { [weak self] in
            while let self, !Task.isCancelled, !self.paused, !self.state.isOver, self.state.player.controller == .computer {
                let turn = (self.state.round, self.state.current)
                defer { if turn != (self.state.round, self.state.current) && !Task.isCancelled { self.save() } }
                if self.pace > 0 {
                    ComputerPlayer.step(&self.state)
                    // Ring the territory being moved into; clear it once the move is made.
                    if case let .occupy(_, to, _) = self.state.phase { self.target = to } else { self.target = nil }
                    try? await Task.sleep(for: .seconds(self.pace))
                } else {
                    ComputerPlayer.playTurn(&self.state)
                    await Task.yield()
                }
            }
            // A cancelled task was stopped on purpose (game abandoned or replaced): it must not save or
            // clear the handle of a newer task.
            guard !Task.isCancelled, let self else { return }
            self.selected = nil; self.target = nil
            self.task = nil
            self.save()
        }
    }

    func stop() { task?.cancel(); task = nil }

    func save() {
        guard let saveURL else { return }
        try? GameSave.write(state, to: saveURL)
    }
}
