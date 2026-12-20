import Foundation
import Testing
import AIRaceCore
@testable import AIRaceUI

/// UI-layer logic: the game controller's tap handling and the image/JSON exporters.
@MainActor @Suite struct ControllerAndExport {
    let cash = ScenarioStore.builtIns().first { $0.id == "cash" }!

    func humanGame() -> GameController {
        let setup = cash.factions.map { PlayerSetup(factionID: $0.id, controller: $0.id == "anthropic" ? .human : .computer) }
        let c = GameController(GameState(scenario: cash, setup: setup, seed: 4))
        c.paused = true
        return c
    }

    @Test func tapsDriveATurn() throws {
        let c = humanGame()
        #expect(c.isHumanTurn && c.state.phase == .reinforce)
        let gb = c.state.board.territoryIndex["great-britain"]!, scand = c.state.board.territoryIndex["scandinavia"]!
        c.tap("iceland")                                   // not ours: refused with a message
        #expect(c.message != nil && c.state.reinforcements == 3)
        c.tap("great-britain")
        #expect(c.state.reinforcements == 2 && c.selected == gb)
        c.placeAll()
        #expect(c.state.phase == .attack)
        c.tap("great-britain"); c.tap("scandinavia")
        #expect(c.selected == gb && c.target == scand)
        #expect(c.marks["great-britain"] == .selected && c.marks["scandinavia"] == .selected)
        c.blitz()
        if case .occupy = c.state.phase {
            c.occupy()
            #expect(c.state.owner[scand] == c.state.faction)
        }
        c.endAttack()
        #expect(c.state.phase == .fortify)
        c.endTurn()
        #expect(!c.isHumanTurn)
        c.stop()
    }

    @Test func tradingFromTheController() {
        let c = humanGame()
        var g = c.state
        g.players[g.current].cards = [Card(territory: nil, kind: .talent), Card(territory: nil, kind: .compute), Card(territory: nil, kind: .capital)]
        let c2 = GameController(g); c2.paused = true
        let set = c2.state.sets().first!
        c2.trade(set)
        #expect(c2.state.reinforcements == 3 + 4 && c2.state.player.cards.isEmpty && c2.message == nil)
        c2.trade([0, 1, 2])                                  // nothing left to trade: refused with a message
        #expect(c2.message != nil)
        c.stop(); c2.stop()
    }

    @Test func attackMarksShowTargets() {
        let c = humanGame()
        c.tap("great-britain"); c.placeAll()
        c.tap("great-britain")
        let targets = c.marks.filter { $0.value == .target }.map(\.key).sorted()
        #expect(targets == ["iceland", "scandinavia"])
        c.stop()
    }

    @Test func computerPlaysInstantlyToTheEnd() async throws {
        let c = GameController(GameState(scenario: cash, setup: [], seed: 9))
        c.pace = 0
        for _ in 0..<600 where !c.state.isOver { try await Task.sleep(for: .milliseconds(20)) }
        #expect(c.state.isOver)
    }

    @Test func exportsEightImagesAndJSON() throws {
        let files = Exporter.images(cash)
        #expect(files.map(\.name) == ["ai-race-board.png", "standings.png"] + cash.continents.map { "\($0.id).png" })
        for f in files { #expect(f.data.starts(with: [0x89, 0x50, 0x4E, 0x47])) }   // PNG signature
        if let dir = ProcessInfo.processInfo.environment["AIRACE_EXPORT_DIR"] {
            for f in files { try f.data.write(to: URL(fileURLWithPath: dir).appending(path: f.name)) }
        }
        let json = try #require(Exporter.json(cash))
        #expect(try ScenarioStore.decode(json.data) == cash)
    }

    @Test func colorHexRoundTrips() {
        #expect(Color(hex: "#CC6B3D").hex == "#CC6B3D")
    }
}

import SwiftUI

/// Library: the store behind the sidebar, duplicate/edit/import/delete.
@MainActor @Suite struct LibraryOps {
    func temp() -> (Library, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: "airace-lib-\(UUID())")
        return (Library(store: ScenarioStore(directory: dir)), dir)
    }

    @Test func builtInsAreNeverOverwritten() {
        let (lib, dir) = temp(); defer { try? FileManager.default.removeItem(at: dir) }
        var cash = lib.scenario("cash")!
        cash.territories[0].armies = 99
        let id = lib.save(cash)!
        #expect(id != "cash")
        #expect(lib.scenario("cash")!.territories[0].armies != 99)
        #expect(lib.scenario(id)!.territories[0].armies == 99)
    }

    @Test func duplicateImportDelete() throws {
        let (lib, dir) = temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let copy = try #require(lib.duplicate(lib.scenario("strength")!))
        #expect(lib.mine.map(\.id) == [copy])
        // Importing a file whose id already exists keeps both.
        let file = dir.appending(path: "in.json")
        try ScenarioStore.encode(lib.scenario(copy)!).write(to: file)
        let imported = try #require(lib.importScenario(from: file))
        #expect(imported != copy && lib.mine.count == 2)
        // Garbage is refused with a message.
        try Data("not json".utf8).write(to: file)
        #expect(lib.importScenario(from: file) == nil && lib.error != nil)
        lib.delete(copy); lib.delete("cash")
        #expect(lib.mine.map(\.id) == [imported] && lib.scenario("cash") != nil)
    }
}
