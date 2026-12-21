import Foundation
import Testing
import AIRaceCore
@testable import AIRaceUI

/// UI-layer logic: the game controller's tap handling and the image/JSON exporters.
@MainActor @Suite struct ControllerAndExport {
    let cash = ScenarioStore.builtIns().first { $0.id == "cash" }!

    func humanGame() -> GameController {
        let setup = cash.factions.map { PlayerSetup(factionID: $0.id, controller: $0.id == "anthropic" ? .human : .computer) }
        let c = GameController(GameState(scenario: cash, setup: setup, seed: 4), saveURL: nil)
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
        g.players[g.current].cards = [Card(territory: nil, kind: .talent), Card(territory: nil, kind: .compute), Card(territory: nil, kind: .trainingData)]
        let c2 = GameController(g, saveURL: nil); c2.paused = true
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
        let c = GameController(GameState(scenario: cash, setup: [], seed: 9), saveURL: nil)
        c.pace = 0
        for _ in 0..<600 where !c.state.isOver { try await Task.sleep(for: .milliseconds(20)) }
        #expect(c.state.isOver)
    }

    @Test func exportsEightImagesAndJSON() throws {
        let files = Exporter.images(cash)
        #expect(files.map(\.name) == ["ai-race-board.png", "standings.png", "strategies.png"] + cash.continents.map { "\($0.id).png" })
        #expect(!Exporter.images(cash.withoutStrategies).map(\.name).contains("strategies.png"))
        for f in files { #expect(f.data.starts(with: [0x89, 0x50, 0x4E, 0x47])) }   // PNG signature
        if let dir = ProcessInfo.processInfo.environment["AIRACE_EXPORT_DIR"] {
            for f in files { try f.data.write(to: URL(fileURLWithPath: dir).appending(path: f.name)) }
        }
        let json = try #require(Exporter.json(cash))
        #expect(try ScenarioStore.decode(json.data) == cash)
    }

    @Test func dispositionImagesRender() throws {
        let ipo = ScenarioStore.builtIns().first { $0.id == "anthropic-ipo-credit-crunch" }!
        let files = Exporter.images(ipo)
        let d = try #require(files.first { $0.name == "dispositions.png" })
        #expect(d.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        if let dir = ProcessInfo.processInfo.environment["AIRACE_EXPORT_DIR"] {
            try d.data.write(to: URL(fileURLWithPath: dir).appending(path: "dispositions.png"))
        }
        // The rings render for every player, including neutrals.
        for f in ipo.factions {
            #expect(ImageRenderer(content: PlayerRings(geometry: DispositionGeometry(ipo), focus: .constant(f.id)).frame(width: 500)).cgImage != nil)
        }
    }

    @Test func strategiesRender() async throws {
        let ipo = ScenarioStore.builtIns().first { $0.id == "anthropic-ipo-credit-crunch" }!
        let d = try #require(Exporter.images(ipo).first { $0.name == "strategies.png" })
        #expect(d.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        if let dir = ProcessInfo.processInfo.environment["AIRACE_EXPORT_DIR"] {
            try d.data.write(to: URL(fileURLWithPath: dir).appending(path: "strategies.png"))
        }
        // Every square's caption, and a card with the edge at 0 or no players, all draw.
        #expect(StrategyCell.edgeText(attack: 2, defense: 0) == "Attack +2")
        #expect(StrategyCell.edgeText(attack: 1, defense: 1) == "Attack +1 · Defense +1")
        #expect(StrategyCell.edgeText(attack: 0, defense: 0) == "No edge")
        var empty = ipo; empty.factions = []; empty.strategyEdge = 0
        #expect(ImageRenderer(content: StrategiesCard(scenario: empty).frame(width: 360)).cgImage != nil)
        let on = await Simulator.run(ipo, config: SimulationConfig(runs: 20, maxRounds: 15, seed: 2))
        let off = await Simulator.run(ipo, config: SimulationConfig(runs: 20, maxRounds: 15, seed: 2, useStrategies: false))
        let png = Exporter.png(FeatureComparison(on: on, off: off, feature: .strategies), width: 900)
        #expect(png?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
        if let dir = ProcessInfo.processInfo.environment["AIRACE_EXPORT_DIR"], let png {
            try png.write(to: URL(fileURLWithPath: dir).appending(path: "strategies-comparison.png"))
        }
    }

    @Test func dispositionViewsSurviveEmptyAndStaleInput() {
        // A scenario with no players (invalid, but importable) draws every view without crashing.
        var empty = cash
        empty.factions = []; empty.relations = []
        let geo = DispositionGeometry(empty)
        #expect(ImageRenderer(content: PlayerRings(geometry: geo, focus: .constant("")).frame(width: 400)).cgImage != nil)
        #expect(ImageRenderer(content: DispositionGraph(geometry: geo).frame(width: 400)).cgImage != nil)
        #expect(ImageRenderer(content: DispositionMatrix(scenario: empty, width: 400)).cgImage != nil)
        // A player picked on one scenario that the next one doesn't have falls back to that scenario's first player.
        let ipo = ScenarioStore.builtIns().first { $0.id == "anthropic-ipo-credit-crunch" }!
        #expect(DispositionsPanel.focusID("tesla", in: ipo) == "tesla")
        #expect(DispositionsPanel.focusID("tesla", in: cash) == cash.factions[0].id)
        #expect(DispositionsPanel.focusID(nil, in: cash) == cash.factions[0].id)
        #expect(DispositionsPanel.focusID("x", in: empty) == "")
        // Geometry is built once and reused: same layout as computing it directly.
        #expect(DispositionGeometry(ipo).layout.map(\.x) == ipo.dispositionLayout().map(\.x))
    }

    @Test func boardSizeIsAlwaysDrawable() {
        var s = cash
        for (w, h) in [(0.0, 0.0), (-5, 10), (.infinity, .nan), (1360, 820)] {
            s.width = w; s.height = h
            let b = s.boardSize
            #expect(b.width >= 1 && b.height >= 1 && b.width.isFinite && b.height.isFinite)
            #expect(ImageRenderer(content: ZoomableBoard(scenario: s).frame(width: 300, height: 200)).cgImage != nil)
        }
        #expect(s.boardSize == CGSize(width: 1360, height: 820))
    }

    @Test func comparisonRenders() async throws {
        let ipo = ScenarioStore.builtIns().first { $0.id == "anthropic-ipo-credit-crunch" }!
        let on = await Simulator.run(ipo, config: SimulationConfig(runs: 20, maxRounds: 15, seed: 2))
        let off = await Simulator.run(ipo, config: SimulationConfig(runs: 20, maxRounds: 15, seed: 2, useDispositions: false))
        let png = Exporter.png(FeatureComparison(on: on, off: off, feature: .dispositions), width: 900)
        #expect(png?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
        if let dir = ProcessInfo.processInfo.environment["AIRACE_EXPORT_DIR"], let png {
            try png.write(to: URL(fileURLWithPath: dir).appending(path: "comparison.png"))
        }
    }

    @Test func matrixShowsOnlyTheLowerLeft() throws {
        // Two players, allies: one row (the second player), one column (the first). The square above the diagonal stays empty.
        var s = cash
        s.relations = []
        s.setDisposition(s.factions[0].id, s.factions[1].id, .allies)
        let r = ImageRenderer(content: DispositionMatrix(scenario: s, width: 600).background(Color.black))
        r.scale = 1
        let img = try #require(r.cgImage)
        let (w, h) = (img.width, img.height)
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        func rgb(_ x: Int, _ y: Int) -> [UInt8] { let i = (y * w + x) * 4; return [px[i], px[i + 1], px[i + 2]] }
        let order = s.dispositionOrder()
        #expect(order.prefix(2) == [s.factions[0].id, s.factions[1].id])
        // Matrix geometry: labels 92 wide, 70 above the first row, squares 38 (capped) across.
        let cell = 38, x0 = 92, y0 = 70
        let allies = rgb(x0 + cell / 2 - 8, y0 + cell / 2 - 8)
        #expect(allies[1] > allies[0] && allies[1] > 100, "row 1 col 0 is the green Allies square: \(allies)")
        #expect(rgb(x0 + cell + cell / 2, y0 + cell / 2) == [0, 0, 0], "row 1 col 1 is on the diagonal: nothing drawn")
        #expect(rgb(x0 + 2 * cell + cell / 2, y0 + cell / 2) == [0, 0, 0], "above the diagonal: nothing drawn")
    }

    @Test func colorHexRoundTrips() {
        #expect(Color(hex: "#CC6B3D").hex == "#CC6B3D")
        #expect(Color(hex: "#F00").hex == "#FF0000")
        #expect(Color(hex: "#FF000080").hex == "#FF0000")
        #expect(Color(hex: "nonsense").hex == "#9AA3AE")
    }

    /// A stopped computer task must not save afterwards, or clear the handle of the task that replaced it.
    @Test func stoppedComputerTaskStaysStopped() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "airace-race-\(UUID()).json")
        defer { GameSave.clear(at: url) }
        let c = GameController(GameState(scenario: cash, setup: [], seed: 2), saveURL: url)
        c.pace = 0.5
        try await Task.sleep(for: .milliseconds(50))
        c.stop()
        GameSave.clear(at: url)
        c.selected = 0; c.target = 1
        try await Task.sleep(for: .milliseconds(700))
        #expect(!FileManager.default.fileExists(atPath: url.path))  // abandoned games stay deleted
        #expect(c.selected == 0 && c.target == 1)
        // Restart, then stop again while the first task is still waking up: the second stop must hold.
        c.paused = false
        try await Task.sleep(for: .milliseconds(30))
        c.stop()
        let moves = c.state.log.count
        try await Task.sleep(for: .milliseconds(1200))
        #expect(c.state.log.count == moves)
    }

    /// During paced computer turns the ring marks only the territory being moved into.
    @Test func computerRingClearsAfterTheMove() async throws {
        let c = GameController(GameState(scenario: cash, setup: [], seed: 5), saveURL: nil)
        c.pace = 0.01
        var sawRing = false
        for _ in 0..<300 {
            try await Task.sleep(for: .milliseconds(3))
            if case let .occupy(_, to, _) = c.state.phase { sawRing = sawRing || c.target == to }
            else { #expect(c.target == nil) }
        }
        c.stop()
        #expect(sawRing || !c.state.log.contains { $0.text.contains(" took ") })   // any conquest showed its ring
    }

    @Test func continentCardNamesAMonopoly() {
        #expect(ContinentCard(scenario: cash, continent: cash.continent("australia")!).holdersLine == "Held by Musk (4)")
        #expect(ContinentCard(scenario: cash, continent: cash.continent("north-america")!).holdersLine.hasPrefix("Contested: Nvidia 4"))
    }

    @Test func invalidBoardsStillRender() {
        var dup = cash; dup.territories[1].id = dup.territories[0].id; dup.factions[1].id = dup.factions[0].id
        var flat = cash; flat.width = 0; flat.height = 0
        for s in [dup, flat] {
            #expect(Exporter.png(BoardCard(scenario: s), width: 600) != nil)
            #expect(Exporter.png(ContinentCard(scenario: s, continent: s.continents[0]), width: 400) != nil)
        }
    }

    /// A continent with a single territory still gets its blob behind the token.
    @Test func singleTerritoryContinentHasAHull() throws {
        var s = cash
        s.width = 400; s.height = 400
        s.continents = [Continent(id: "solo", name: "", subtitle: "", bonus: 1, labelX: 0, labelY: 0)]
        s.territories = [Territory(id: "x", name: "", continent: "solo", x: 200, y: 200, owner: "anthropic", armies: 1)]
        s.links = []
        let r = ImageRenderer(content: BoardCanvas(scenario: s).frame(width: 400, height: 400))
        r.scale = 1
        let img = try #require(r.cgImage)
        let ctx = try #require(CGContext(data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 1600,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: 400, height: 400))
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        func rgb(_ x: Int, _ y: Int) -> [UInt8] { let i = (y * 400 + x) * 4; return [px[i], px[i + 1], px[i + 2]] }
        #expect(rgb(240, 200) == [0x23, 0x2B, 0x36])          // hull colour 40 points right of the centre
        #expect(rgb(330, 200) == [0x1A, 0x20, 0x29])          // board colour outside the blob
    }
}

import SwiftUI

/// Library: the store behind the sidebar, duplicate/edit/import/delete.
@MainActor @Suite struct LibraryOps {
    func temp() -> (Library, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: "airace-lib-\(UUID())")
        // Tests never touch the real autosave: the game slot lives in the temp folder too.
        return (Library(store: ScenarioStore(directory: dir.appending(path: "Scenarios")), saveURL: dir.appending(path: "savedgame.json")), dir)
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

    /// An imported id that is a path gets a fresh id and lands inside the scenarios folder.
    @Test func importCannotEscapeTheScenariosFolder() throws {
        let (lib, dir) = temp(); defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sentinel = dir.appending(path: "savedgame.json")
        try Data("ORIGINAL".utf8).write(to: sentinel)
        var s = lib.scenario("cash")!; s.id = "../savedgame"
        let file = dir.appending(path: "evil.json")
        try ScenarioStore.encode(s).write(to: file)
        let id = try #require(lib.importScenario(from: file))
        #expect(id != "../savedgame" && ScenarioStore.isSafeID(id))
        #expect(try String(contentsOf: sentinel, encoding: .utf8) == "ORIGINAL")
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "Scenarios/\(id).json").path))
    }

    /// The library's game slot is the one it was given, so tests never overwrite a real saved game.
    @Test func libraryUsesItsOwnSaveSlot() throws {
        let (lib, dir) = temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let cash = lib.scenario("cash")!
        lib.startGame(cash, setup: cash.factions.map { PlayerSetup(factionID: $0.id, controller: .human) }, seed: 1, shuffle: false)
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "savedgame.json").path))
        let again = Library(store: lib.store, saveURL: dir.appending(path: "savedgame.json"))
        #expect(again.game != nil)
        lib.abandonGame()
        #expect(!FileManager.default.fileExists(atPath: dir.appending(path: "savedgame.json").path))
        again.game?.stop()
    }
}
