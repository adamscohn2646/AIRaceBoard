import Foundation
import Testing
import Synchronization
@testable import AIRaceCore

// MARK: Fixtures

let builtIns = ScenarioStore.builtIns()
func builtIn(_ id: String) -> Scenario { builtIns.first { $0.id == id }! }

/// A three-territory line A–B–C plus D off C, two players and a one-continent bonus.
func tiny(goal: Int? = nil, limit: Int? = nil) -> Scenario {
    Scenario(id: "tiny", name: "Tiny", date: "", summary: "",
             factions: [Faction(id: "red", name: "Red", shortName: "Red", color: "#ff0000"),
                        Faction(id: "blue", name: "Blue", shortName: "Blue", color: "#0000ff"),
                        Faction(id: "grey", name: "Grey", shortName: "Grey", color: "#888888", isNeutral: true)],
             continents: [Continent(id: "west", name: "West", subtitle: "", bonus: 2, labelX: 0, labelY: 0),
                          Continent(id: "east", name: "East", subtitle: "", bonus: 5, labelX: 0, labelY: 0)],
             territories: [Territory(id: "a", name: "A", continent: "west", x: 0, y: 0, owner: "red", armies: 10, card: .talent),
                           Territory(id: "b", name: "B", continent: "west", x: 1, y: 0, owner: "blue", armies: 1, brand: "Blu", card: .compute),
                           Territory(id: "c", name: "C", continent: "east", x: 2, y: 0, owner: "blue", armies: 3, card: .trainingData),
                           Territory(id: "d", name: "D", continent: "east", x: 3, y: 0, owner: "grey", armies: 2, card: .talent)],
             links: [Link("a", "b"), Link("b", "c"), Link("c", "d")], territoryGoal: goal, turnLimit: limit)
}

func game(_ s: Scenario, seed: UInt64 = 7) -> GameState {
    GameState(scenario: s, setup: s.factions.map { PlayerSetup(factionID: $0.id, controller: .human) }, seed: seed)
}

/// Moves the fewest armies allowed into a just-conquered territory.
func moveIn(_ g: inout GameState) throws {
    if case let .occupy(_, _, m) = g.phase { try g.occupy(m) }
}

func expectFail(_ e: GameError, sourceLocation: SourceLocation = #_sourceLocation, _ body: () throws -> Void) {
    do { try body(); Issue.record("expected \(e)", sourceLocation: sourceLocation) }
    catch { if (error as? GameError) != e { Issue.record("expected \(e), got \(error)", sourceLocation: sourceLocation) } }
}

// MARK: Scenario data matches the PDF

@Suite struct ScenarioData {
    @Test func builtInsLoadAndValidate() {
        #expect(builtIns.map(\.id) == ["strength", "cash", "amazon", "anthropic-ipo-credit-crunch"])
        for s in builtIns { #expect(s.validate().isEmpty, "\(s.id): \(s.validate())") }
    }

    @Test func classicMapShape() {
        for s in builtIns {
            #expect(s.territories.count == 42)
            #expect(s.links.count == 83)
            let sizes = Dictionary(grouping: s.territories, by: \.continent).mapValues(\.count)
            #expect(sizes == ["north-america": 9, "europe": 7, "asia": 12, "south-america": 4, "africa": 6, "australia": 4])
            #expect(s.continents.map(\.bonus) == [5, 5, 7, 2, 3, 2])
            #expect(s.linked("alaska", "kamchatka") && s.linked("brazil", "north-africa") && s.linked("greenland", "iceland"))
        }
    }

    @Test func cashBoardMatchesStandingsImage() {
        let st = Dictionary(uniqueKeysWithValues: builtIn("cash").standings.map { ($0.faction.id, ($0.territories, $0.armies)) })
        #expect(st["china"]! == (7, 17)); #expect(st["musk"]! == (7, 16)); #expect(st["anthropic"]! == (7, 15))
        #expect(st["openai"]! == (7, 8)); #expect(st["google"]! == (4, 30)); #expect(st["nvidia"]! == (4, 6))
        #expect(st["meta"]! == (2, 9)); #expect(st["neutral"]! == (2, 8)); #expect(st["hyperscalers"]! == (1, 9))
        #expect(st["waymo"]! == (1, 4))
    }

    @Test func strengthBoardCounts() {
        let st = Dictionary(uniqueKeysWithValues: builtIn("strength").standings.map { ($0.faction.id, $0.territories) })
        #expect(st == ["china": 7, "openai": 7, "musk": 7, "anthropic": 7, "google": 4, "nvidia": 4, "meta": 2, "neutral": 2, "hyperscalers": 1, "waymo": 1])
    }

    @Test func amazonBoardSplitsHyperscalers() {
        let s = builtIn("amazon")
        #expect(s.faction("hyperscalers") == nil)
        #expect(s.territory("quebec")!.owner == "microsoft")
        #expect(s.territory("western-europe")!.owner == "amazon")
    }

    @Test func ledgerAndHolders() {
        let s = builtIn("cash")
        #expect(s.ledger("europe").first?.id == "iceland")
        let h = s.holders(of: "north-america").map { "\($0.faction.shortName) \($0.count)" }
        #expect(h.first == "Nvidia 4")
    }

    @Test func jsonRoundTrip() throws {
        for s in builtIns { #expect(try ScenarioStore.decode(ScenarioStore.encode(s)) == s) }
    }
}

// MARK: Rules

@Suite struct Rules {
    @Test func turnOrderSkipsNeutralsAndEmptyFactions() {
        let g = game(builtIn("cash"))
        #expect(g.players.count == 9)
        #expect(!g.players.contains { g.scenario.factions[$0.faction].isNeutral })
    }

    @Test func reinforcementMinimumAndContinentBonus() {
        var s = tiny()
        var g = game(s)
        #expect(g.reinforcement(for: 0) == 3)          // 1 territory → minimum 3, West not whole
        s.territories[1].owner = "red"
        g = game(s)
        #expect(g.reinforcement(for: 0) == 3 + 2)      // owns West
        // 12 territories and no whole continent → 12 / 3 = 4.
        var big = game(builtIn("cash"))
        big.owner = Array(repeating: 1, count: 42)
        var picked = 0
        for m in big.board.members { for t in m.dropFirst() where picked < 12 { big.owner[t] = 0; picked += 1 } }
        #expect(big.held(by: 0) == 12 && !big.board.members.indices.contains { big.ownsContinent($0, 0) })
        #expect(big.reinforcement(for: 0) == 4)
    }

    @Test func snapshotsRecordMonopolies() {
        var s = tiny()
        s.territories[1].owner = "red"
        let g = game(s)
        #expect(g.snapshots[0].monopolies == [0, -1])      // Red holds West; East is split
    }

    @Test func tradeValuesFollowClassicSchedule() {
        #expect((0..<8).map(GameState.tradeValue) == [4, 6, 8, 10, 12, 15, 20, 25])
    }

    @Test func setRules() {
        func c(_ k: CardKind...) -> [Card] { k.map { Card(territory: nil, kind: $0) } }
        #expect(GameState.isSet(c(.talent, .talent, .talent)))
        #expect(GameState.isSet(c(.talent, .compute, .trainingData)))
        #expect(GameState.isSet(c(.talent, .talent, .wild)))
        #expect(!GameState.isSet(c(.talent, .talent, .compute)))
        #expect(!GameState.isSet(c(.talent, .compute)))
    }

    @Test func placingMovesToAttackWhenSpent() throws {
        var g = game(tiny())
        #expect(g.phase == .reinforce && g.reinforcements == 3)
        expectFail(.notYours) { try g.place(1, 1) }
        expectFail(.badCount) { try g.place(0, 4) }
        try g.place(0, 2); #expect(g.phase == .reinforce)
        try g.place(0, 1); #expect(g.phase == .attack); #expect(g.armies[0] == 13)
    }

    @Test func attackValidation() throws {
        var g = game(tiny())
        try g.place(0, 3)
        expectFail(.notAdjacent) { try g.attack(from: 0, to: 2, dice: 3) }
        expectFail(.badDice) { try g.attack(from: 0, to: 1, dice: 4) }
        expectFail(.notYours) { try g.attack(from: 1, to: 0, dice: 1) }
    }

    @Test func diceResolutionIsConsistent() throws {
        for seed in 1...300 as ClosedRange<UInt64> {
            var g = game(tiny(), seed: seed)
            try g.place(0, 3)
            let before = (g.armies[0], g.armies[1])
            let b = try g.attack(from: 0, to: 1, dice: 3)
            #expect(b.attack.count == 3 && b.defend.count == 1)
            #expect(b.attack == b.attack.sorted(by: >))
            #expect(b.attackerLost + b.defenderLost == 1)
            #expect(b.defenderLost == (b.attack[0] > b.defend[0] ? 1 : 0))   // ties go to the defender
            #expect(g.armies[0] == before.0 - b.attackerLost)
        }
    }

    @Test func conquestOccupyAndCardDraw() throws {
        var g = game(tiny(), seed: 3)
        try g.place(0, 3)
        let battles = try g.blitz(from: 0, to: 1)
        #expect(battles.last!.conquered)
        guard case let .occupy(from, to, minimum) = g.phase else { Issue.record("expected occupy"); return }
        #expect(from == 0 && to == 1 && minimum >= 1)
        #expect(g.owner[1] == 0 && g.brand(1) == nil)
        expectFail(.badCount) { try g.occupy(g.armies[0]) }
        try g.occupy(minimum)
        #expect(g.phase == .attack)
        try g.endAttack()
        let cardsBefore = g.players[0].cards.count
        try g.endTurn()
        #expect(g.players[0].cards.count == cardsBefore + 1)
        #expect(g.faction == 1 && g.phase == .reinforce)
    }

    @Test func eliminationWinsAndTransfersCards() throws {
        var s = tiny()
        s.territories[2].owner = "grey"      // Blue holds only B
        var g = game(s, seed: 5)
        let blue = g.players.firstIndex { $0.faction == 1 }!
        g.players[blue].cards = [Card(territory: nil, kind: .wild)]
        try g.place(0, 3)
        try g.blitz(from: 0, to: 1)
        #expect(!g.players[blue].alive)
        #expect(g.players[0].cards.count == 1)
        guard case let .occupy(_, _, m) = g.phase else { Issue.record("expected occupy"); return }
        try g.occupy(m)
        #expect(g.isOver && g.winner == 0 && g.outcome == .elimination)
    }

    @Test func territoryGoalWins() throws {
        var g = game(tiny(goal: 2), seed: 9)
        try g.place(0, 3)
        try g.blitz(from: 0, to: 1)
        guard case let .occupy(_, _, m) = g.phase else { Issue.record("expected occupy"); return }
        try g.occupy(m)
        #expect(g.isOver && g.outcome == .territoryGoal && g.winner == 0)
    }

    @Test func turnLimitEndsWithLeader() throws {
        var g = game(tiny(limit: 2))
        for _ in 0..<4 where !g.isOver {
            try g.place(g.owner.firstIndex(of: g.faction)!, g.reinforcements)
            try g.endTurn()
        }
        #expect(g.isOver && g.outcome == .turnLimit)
        #expect(g.winner == g.leader())
        // A 2-round game ends in round 2 (not 3): snapshots are the start (0) and the end of rounds 1 and 2.
        #expect(g.round == 2 && g.snapshots.map(\.round) == [0, 1, 2])
        #expect(g.log.last?.round == 2)
    }

    @Test func fortifyNeedsConnectedPathAndEndsTurn() throws {
        var s = tiny()
        s.territories[1].owner = "red"; s.territories[1].armies = 1
        s.territories[2].owner = "red"
        s.territories.append(Territory(id: "e", name: "E", continent: "east", x: 4, y: 0, owner: "blue", armies: 1))
        s.links.append(Link("d", "e"))
        var g = game(s)
        try g.place(0, g.reinforcements)
        try g.endAttack()
        expectFail(.badCount) { try g.fortify(from: 0, to: 2, count: g.armies[0]) }
        try g.fortify(from: 0, to: 2, count: 5)                 // A → C through B
        #expect(g.armies[2] == 8)
        #expect(g.faction == 1)                                  // turn passed to Blue
    }

    @Test func fortifyBlockedByEnemyTerritory() throws {
        var s = tiny()
        s.territories[2].owner = "red"                           // A and C red, B blue between
        var g = game(s)
        try g.place(0, g.reinforcements)
        try g.endAttack()
        expectFail(.notConnected) { try g.fortify(from: 0, to: 2, count: 1) }
    }

    @Test func mustTradeAtFiveCardsAndTradeAddsArmies() throws {
        var g = game(tiny())
        g.players[0].cards = [.init(territory: 0, kind: .talent), .init(territory: nil, kind: .talent), .init(territory: nil, kind: .talent),
                              .init(territory: nil, kind: .compute), .init(territory: nil, kind: .trainingData)]
        #expect(g.mustTrade)
        expectFail(.mustTrade) { try g.place(0, 1) }
        expectFail(.invalidSet) { try g.trade([0, 1, 3]) }
        #expect(!g.sets().isEmpty)
        let armiesA = g.armies[0]
        try g.trade([0, 1, 2])
        #expect(g.reinforcements == 3 + 4)
        #expect(g.armies[0] == armiesA + 2)                      // owned-territory bonus
        #expect(g.tradeCount == 1 && g.players[0].cards.count == 2 && g.discard.count == 3)
    }

    @Test func savedGameRoundTrips() throws {
        var g = game(builtIn("cash"))
        ComputerPlayer.playTurn(&g)
        let url = FileManager.default.temporaryDirectory.appending(path: "airace-test-\(UUID()).json")
        try GameSave.write(g, to: url)
        let r = try #require(GameSave.read(from: url))
        #expect(r.owner == g.owner && r.armies == g.armies && r.current == g.current && r.phase == g.phase && r.rng.state == g.rng.state)
        GameSave.clear(at: url)
        #expect(GameSave.read(from: url) == nil)
    }
}

// MARK: Computer player and simulation

@Suite struct ComputerAndSimulation {
    @Test func computerFinishesWholeGamesLegally() {
        for s in builtIns {
            for seed in 1...5 as ClosedRange<UInt64> {
                var g = GameState(scenario: s, setup: [], seed: seed, logging: false)
                var turns = 0
                while !g.isOver && g.round <= 300 {
                    ComputerPlayer.playTurn(&g); turns += 1
                    #expect(g.armies.allSatisfy { $0 >= 1 })
                    #expect(g.phase == .reinforce || g.isOver)
                }
                #expect(turns > 0)
                #expect(g.owner.count == 42)
            }
        }
    }

    @Test func sameSeedSameGame() {
        let s = builtIn("cash")
        let a = Simulator.play(s, config: SimulationConfig(maxRounds: 40, seed: 42), index: 3)
        let b = Simulator.play(s, config: SimulationConfig(maxRounds: 40, seed: 42), index: 3)
        #expect(a.winner == b.winner && a.rounds == b.rounds && a.snapshots == b.snapshots)
    }

    @Test func simulationStatisticsAreConsistent() async {
        let s = builtIn("cash")
        let cfg = SimulationConfig(runs: 40, maxRounds: 30, seed: 11)
        let r = await Simulator.run(s, config: cfg)
        #expect(r.games == 40)
        #expect(r.outrightWins.reduce(0, +) + r.capLeads.reduce(0, +) == 40)
        #expect(r.lengths.values.reduce(0, +) == 40)
        let shares = r.players.map(r.winShare).reduce(0, +)
        #expect(abs(shares - 1) < 1e-9)
        // Territories always sum to 42 in every averaged round.
        for round in 0..<r.meanTerritories[0].count {
            let total = r.meanTerritories.reduce(0) { $0 + $1[round] }
            #expect(abs(total - 42) < 1e-6)
        }
        #expect(r.csv().split(separator: "\n").count == r.players.count + 1)
        #expect(r.roundsObserved >= 40)
        for c in r.continentHolds { #expect(c.reduce(0, +) <= r.roundsObserved) }
        #expect(!r.players.contains(s.factions.firstIndex { $0.id == "neutral" }!))
    }

    @Test func aggressionChangesPlay() {
        let s = builtIn("cash")
        let calm = Simulator.play(s, config: SimulationConfig(maxRounds: 10, seed: 5, aggression: Dictionary(uniqueKeysWithValues: s.factions.map { ($0.id, 0.0) })), index: 0)
        let wild = Simulator.play(s, config: SimulationConfig(maxRounds: 10, seed: 5, aggression: Dictionary(uniqueKeysWithValues: s.factions.map { ($0.id, 1.0) })), index: 0)
        #expect(calm.snapshots != wild.snapshots)
    }
}

// MARK: Editor operations

@Suite struct EditorOps {
    @Test func addAndRemoveTerritoryCleansLinks() {
        var s = tiny()
        let id = s.addTerritory(name: "New Land", x: 5, y: 5)
        #expect(id == "new-land")
        let second = s.addTerritory(name: "New Land", x: 1, y: 1)
        #expect(second == "new-land-2")
        let added = s.toggleLink(id, "a")
        #expect(added)
        #expect(s.linked("a", id))
        s.removeTerritory(id)
        #expect(!s.links.contains { $0.touches(id) })
    }

    @Test func toggleLinkIsSymmetric() {
        var s = tiny()
        let stillThere = s.toggleLink("b", "a")   // existed as a–b, now removed
        #expect(!stillThere)
        #expect(!s.linked("a", "b"))
        let selfLink = s.toggleLink("a", "a")
        #expect(!selfLink)
    }

    @Test func validationCatchesProblems() {
        var s = tiny()
        #expect(s.validate().isEmpty)
        s.territories[0].armies = 0
        s.territories[1].owner = "ghost"
        s.links.removeAll { $0.touches("d") }
        let v = s.validate()
        #expect(v.contains { $0.contains("at least one army") })
        #expect(v.contains { $0.contains("missing player") })
        #expect(v.contains { $0.contains("cannot be reached") })
    }

    @Test func validationNeedsTwoActivePlayers() {
        var s = tiny()
        for i in s.territories.indices { s.territories[i].owner = "red" }
        #expect(s.validate().contains { $0.contains("two non-neutral") })
    }

    @Test func removeFactionAndContinentReassign() {
        var s = tiny()
        s.removeFaction("blue", heir: "grey")
        #expect(s.faction("blue") == nil && s.territory("b")!.owner == "grey" && s.territory("b")!.brand == nil)
        s.removeContinent("east", heir: "west")
        #expect(s.territories.allSatisfy { $0.continent == "west" })
    }

    @Test func renameTerritoryIDUpdatesLinks() {
        var s = tiny()
        let renamed = s.renameTerritoryID("b", to: "bee")
        #expect(renamed)
        #expect(s.linked("a", "bee") && s.linked("bee", "c"))
        let clash = s.renameTerritoryID("a", to: "c")
        #expect(!clash)
    }

    @Test func storeSavesLoadsDeletes() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "airace-store-\(UUID())")
        let store = ScenarioStore(directory: dir)
        let s = builtIn("cash").duplicated(name: "Mine")
        try store.save(s)
        #expect(store.load() == [s])
        try store.delete(s.id)
        #expect(store.load().isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }
}


// MARK: Regressions from the code review

@Suite struct ReviewRegressions {
    @Test func duplicateIDsAreReportedNotFatal() {
        var s = tiny()
        s.territories[1].id = "a"
        s.factions[1].id = "red"
        let b = Board(s)                                    // used to trap in Dictionary(uniqueKeysWithValues:)
        #expect(b.territoryIndex["a"] == 0 && b.factionIndex["red"] == 0)
        #expect(s.validate().contains { $0.contains("Duplicate territory") } && s.validate().contains { $0.contains("Duplicate player") })
    }

    @Test func validationCatchesSizeContinentsAndNegativeBonus() {
        var s = tiny()
        s.width = 0
        s.continents[0].bonus = -5
        let v = s.validate()
        #expect(v.contains { $0.contains("width and height") } && v.contains { $0.contains("can't be negative") })
        var none = tiny(); none.continents = []
        #expect(none.validate().contains { $0.contains("at least one continent") })
    }

    @Test func negativeBonusNeverStallsATurn() {
        var s = tiny()
        s.territories[1].owner = "red"                      // red owns West
        s.continents[0].bonus = -10
        let g = game(s)
        #expect(g.reinforcement(for: 0) == 1)
        // Simulator.play used to hang (bonus -3) or trap (bonus -5) on an unchecked board.
        for bonus in [-3, -5, -10] {
            s.continents[0].bonus = bonus
            let r = Simulator.play(s, config: SimulationConfig(maxRounds: 20, seed: 1), index: 0)
            #expect(r.rounds <= 20)
        }
    }

    @Test func invalidScenariosSimulateNothing() async {
        var dup = builtIn("cash"); dup.territories[1].id = dup.territories[0].id
        var noContinents = builtIn("cash"); noContinents.continents = []
        var noFactions = builtIn("cash"); noFactions.factions = []
        var allNeutral = builtIn("cash"); for i in allNeutral.factions.indices { allNeutral.factions[i].isNeutral = true }
        for s in [dup, noContinents, noFactions, allNeutral] {
            #expect(!s.validate().isEmpty)
            let r = await Simulator.run(s, config: SimulationConfig(runs: 5, maxRounds: 5))
            #expect(r.games == 0)
        }
    }

    @Test func roundCapAndLimitAreExact() async {
        var s = builtIn("cash"); s.turnLimit = 2
        let g = Simulator.play(s, config: SimulationConfig(maxRounds: 60, seed: 3), index: 0)
        #expect(g.rounds == 2 && g.outcome == .turnLimit && g.snapshots.map(\.round) == [0, 1, 2])
        let r = await Simulator.run(builtIn("cash"), config: SimulationConfig(runs: 10, maxRounds: 10, seed: 2))
        #expect(r.meanTerritories[0].count <= 11)                 // rounds 0…10, not 1…11
        #expect(r.lengths.keys.allSatisfy { $0 <= 10 })
        #expect(r.roundsObserved <= 10 * 10)
    }

    @Test func earlyWinKeepsTheStartingBoard() throws {
        var s = tiny()
        s.territories[2].owner = "grey"                       // blue holds only B, with 1 army
        var g = game(s)
        try g.place(0, g.reinforcements)
        while !g.isOver {
            if case let .occupy(_, _, m) = g.phase { try g.occupy(m); continue }
            try g.attack(from: 0, to: 1, dice: 3)
        }
        #expect(g.outcome == .elimination && g.winner == 0)
        #expect(g.snapshots.map(\.round) == [0, 1])
        #expect(g.snapshots[0].territories == [1, 1, 2] && g.snapshots[1].territories == [2, 0, 2])
    }

    @Test func eliminationWithSixCardsForcesATrade() throws {
        var s = tiny()
        s.factions.append(Faction(id: "green", name: "Green", shortName: "Green", color: "#00ff00"))
        s.territories[2].owner = "green"; s.territories[3].owner = "green"   // Blue holds only B (1 army)
        var g = game(s)
        g.players[0].cards = (0..<3).map { _ in Card(territory: nil, kind: .compute) }
        g.players[1].cards = (0..<3).map { _ in Card(territory: nil, kind: .trainingData) }
        try g.place(0, g.reinforcements)
        while true {
            if case .occupy = g.phase { break }
            try g.attack(from: 0, to: 1, dice: 3)
        }
        try moveIn(&g)
        // Blue is out and its three cards come to Red: six in hand must be traded before attacking on.
        #expect(!g.players[1].alive && g.players[0].cards.count == 6 && !g.isOver)
        #expect(g.phase == .reinforce && g.mustTrade)
        expectFail(.mustTrade) { try g.place(0, 1) }
        try g.trade(g.tradeOptions()[0])
        #expect(g.players[0].cards.count == 3 && g.reinforcements == 4)
    }

    @Test func emptyDeckReshufflesTheDiscards() throws {
        var g = game(tiny())
        g.discard = g.deck; g.deck = []
        try g.place(0, g.reinforcements)
        while g.owner[1] != 0 {
            if case .occupy = g.phase { break }
            try g.attack(from: 0, to: 1, dice: 3)
        }
        try moveIn(&g)
        try g.endAttack(); try g.endTurn()
        #expect(g.players[0].cards.count == 1 && g.discard.isEmpty && g.deck.count == 5)
    }

    @Test func tradeOptionsAreDistinctAndPreferTheBonus() {
        var g = game(tiny())
        g.players[0].cards = (0..<4).map { _ in Card(territory: nil, kind: .talent) } + [Card(territory: 0, kind: .talent)]
        #expect(g.sets().count == 10)
        let opts = g.tradeOptions()
        #expect(opts.count == 2)                                   // plain triple, and a triple with +2 on A
        #expect(g.tradeBonus(opts[0]) == 0 && g.tradeBonus(opts[1]) == nil)
    }

    @Test func computerTakesTheTradeBonus() {
        var g = game(tiny())
        g.players[0].cards = (0..<3).map { _ in Card(territory: nil, kind: .talent) } + [Card(territory: 0, kind: .talent)]
        let a = g.armies[0]
        ComputerPlayer.step(&g)
        #expect(g.tradeCount == 1 && g.armies[0] == a + 2)
    }

    @Test func neutralsAreNotWeakVictims() {
        let g = game(tiny())                                       // Grey (neutral) holds 1 territory, Blue holds 2
        let neutral = ComputerPlayer.value(g, 3, for: 0), blue = ComputerPlayer.value(g, 1, for: 0)
        #expect(blue - neutral > 2.5)
        #expect(ComputerPlayer.value(g, 3, for: 0) < 3)
    }

    @Test func standingsCompareTheirContinentBreakdown() {
        let f = Faction(id: "x", name: "X", shortName: "X", color: "#000000")
        let a = Standing(faction: f, territories: 2, armies: 2, perContinent: [.init(name: "Asia", count: 2)])
        let b = Standing(faction: f, territories: 2, armies: 2, perContinent: [.init(name: "Europe", count: 2)])
        #expect(a != b)
    }

    @Test func csvQuotesAwkwardNames() async {
        var s = builtIn("cash")
        s.factions[0].name = "Acme \"AI\"\nCorp, Inc."
        let r = await Simulator.run(s, config: SimulationConfig(runs: 2, maxRounds: 3))
        let csv = r.csv()
        #expect(csv.contains("\"Acme \"\"AI\"\"\nCorp, Inc.\""))
        #expect(SimulationResult.csvField("plain") == "plain")
    }

    @Test func progressIsBatched() async {
        let calls = Mutex<[Int]>([])
        _ = await Simulator.run(builtIn("cash"), config: SimulationConfig(runs: 400, maxRounds: 3)) { n in calls.withLock { $0.append(n) } }
        let c = calls.withLock { $0 }
        #expect(c.count <= 201 && c.max() == 400)
    }

    @Test func storeRejectsUnsafeIDsAndBuiltIns() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "airace-store-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScenarioStore(directory: root.appending(path: "Scenarios"))
        var s = tiny()
        for bad in ["../savedgame", "a/b", "", ".hidden", "x..y", "naïve"] {
            s.id = bad
            #expect(throws: ScenarioStore.StoreError.badID(bad)) { try store.save(s) }
        }
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "savedgame.json").path))
        s.id = "cash"
        #expect(throws: ScenarioStore.StoreError.builtInReadOnly) { try store.save(s) }
        #expect(throws: ScenarioStore.StoreError.builtInReadOnly) { try store.delete("cash") }
        s.id = "ok_id-1"
        try store.save(s)
        #expect(store.load().map(\.id) == ["ok_id-1"])
    }
}

// MARK: Anthropic IPO scenario and dispositions

/// A red hub bordering one territory per other player, each with the given disposition toward red and armies.
func star(_ others: [(String, Disposition, Int)]) -> Scenario {
    let hub = Territory(id: "hub", name: "Hub", continent: "m", x: 0, y: 0, owner: "red", armies: 20)
    return Scenario(id: "star", name: "Star", date: "", summary: "",
                    factions: [Faction(id: "red", name: "Red", shortName: "Red", color: "#ff0000")]
                        + others.map { Faction(id: $0.0, name: $0.0, shortName: $0.0, color: "#888888") },
                    continents: [Continent(id: "m", name: "M", subtitle: "", bonus: 2, labelX: 0, labelY: 0)],
                    territories: [hub] + others.map { Territory(id: "t-\($0.0)", name: $0.0, continent: "m", x: 1, y: 1, owner: $0.0, armies: $0.2) },
                    links: others.map { Link("hub", "t-\($0.0)") },
                    relations: others.map { Relation("red", $0.0, $0.1) })
}

/// The territory red's computer player would attack first, or nil.
func firstTarget(_ s: Scenario) -> String? {
    var g = GameState(scenario: s, setup: [], seed: 3, logging: false)
    g.phase = .attack
    return ComputerPlayer.bestAttack(g).map { s.territories[$0.1].id }
}

@Suite struct Dispositions {
    let ipo = builtIn("anthropic-ipo-credit-crunch")

    @Test func ipoBoardMatchesStandingsImage() {
        let st = Dictionary(uniqueKeysWithValues: ipo.standings.map { ($0.faction.id, ($0.territories, $0.armies)) })
        let want: [String: (Int, Int)] = ["anthropic": (6, 28), "china": (6, 17), "openai": (6, 15), "google": (5, 30), "spacex": (5, 10),
                                          "nvidia": (4, 6), "microsoft": (2, 10), "meta": (2, 9), "tesla": (2, 5), "amazon": (1, 14),
                                          "waymo": (1, 4), "tsmc": (1, 5), "broadcom": (1, 3)]
        #expect(st.count == want.count)
        for (id, w) in want { #expect(st[id]! == w, "\(id)") }
        #expect(ipo.faction("hyperscalers") == nil && ipo.faction("musk") == nil)
        #expect(ipo.territory("quebec")!.owner == "microsoft" && ipo.territory("western-europe")!.owner == "microsoft")
        #expect(ipo.territory("north-africa")!.owner == "amazon" && ipo.territory("kamchatka")!.owner == "google")
        #expect(ipo.territory("kamchatka")!.detail == "Gemini 4, Antigravity")
        #expect(ipo.territory("siam")!.brand == "xAI" && ipo.territory("siam")!.owner == "spacex")
        #expect(ipo.territory("peru")!.owner == "tesla" && ipo.territory("peru")!.brand == nil)
        #expect(ipo.factions.filter(\.isNeutral).map(\.id) == ["tsmc", "broadcom"])
        #expect(Set(ipo.factions.filter { !$0.isNeutral }.map(\.color)).count == 11)
    }

    @Test func ipoDispositionsAsSet() {
        let d = ipo.disposition
        #expect(d("tesla", "spacex") == .allies && d("spacex", "tesla") == .allies)
        #expect(d("microsoft", "openai") == .allies && d("google", "waymo") == .allies)
        #expect(d("openai", "spacex") == .enemies && d("anthropic", "nvidia") == .enemies)
        #expect(d("google", "spacex") == .partners && d("spacex", "anthropic") == .partners)
        #expect(d("amazon", "spacex") == .competitors && d("anthropic", "openai") == .competitors)
        #expect(d("broadcom", "nvidia") == .competitors && d("tsmc", "nvidia") == .partners)
        // Proposed from research and confirmed.
        for (x, y) in [("anthropic", "amazon"), ("anthropic", "google"), ("anthropic", "microsoft"), ("openai", "amazon"),
                       ("openai", "nvidia"), ("microsoft", "nvidia"), ("meta", "nvidia"), ("spacex", "nvidia")] {
            #expect(d(x, y) == .partners, "\(x)–\(y)")
        }
        #expect(d("china", "anthropic") == .enemies)
        for (x, y) in [("tesla", "openai"), ("google", "nvidia"), ("amazon", "nvidia"), ("microsoft", "amazon")] {
            #expect(d(x, y) == .competitors, "\(x)–\(y)")
        }
        #expect(ipo.relations.count == 37)
        for f in ipo.factions where !f.isNeutral {
            #expect(d("tsmc", f.id) == .partners)
            #expect(d("broadcom", f.id) == (f.id == "nvidia" ? .competitors : .partners))
        }
        let b = Board(ipo), i = b.factionIndex
        #expect(b.dispositions[i["tesla"]!][i["spacex"]!] == .allies && b.dispositions[i["spacex"]!][i["tesla"]!] == .allies)
    }

    @Test func olderFilesWithoutDispositionsStillLoad() throws {
        var json = try JSONSerialization.jsonObject(with: ScenarioStore.encode(ipo)) as! [String: Any]
        json["relations"] = nil
        let old = try ScenarioStore.decode(JSONSerialization.data(withJSONObject: json))
        #expect(old.relations.isEmpty && old.disposition("tesla", "spacex") == .competitors)
        #expect(try ScenarioStore.decode(ScenarioStore.encode(ipo)) == ipo)
        // A saved game made before dispositions existed carries its scenario the same way.
        var g = try JSONSerialization.jsonObject(with: JSONEncoder().encode(GameState(scenario: ipo, setup: [], seed: 1))) as! [String: Any]
        var board = g["board"] as! [String: Any]; board["relations"] = nil; g["board"] = board
        let loaded = try JSONDecoder().decode(GameState.self, from: JSONSerialization.data(withJSONObject: g))
        #expect(loaded.board.dispositions.allSatisfy { $0.allSatisfy { $0 == .competitors } })
    }

    @Test func editingDispositions() {
        var s = tiny()
        s.setDisposition("red", "blue", .allies)
        #expect(s.relations == [Relation("red", "blue", .allies)])
        s.setDisposition("blue", "red", .enemies)
        #expect(s.relations == [Relation("blue", "red", .enemies)])
        s.setDisposition("red", "red", .allies)
        #expect(s.relations.count == 1)
        s.setDisposition("red", "blue", .competitors)
        #expect(s.relations.isEmpty)
        s.setDisposition("red", "grey", .partners)
        s.removeFaction("grey", heir: "blue")
        #expect(s.relations.isEmpty && s.validate().isEmpty)
        s.relations = [Relation("red", "ghost", .allies), Relation("red", "red", .enemies), Relation("red", "blue", .allies), Relation("blue", "red", .enemies)]
        let issues = s.validate()
        #expect(issues.contains("A disposition names a missing player."))
        #expect(issues.contains("A player can't have a disposition toward itself."))
        #expect(issues.contains("Two dispositions for blue–red."))
    }

    @Test func armiesMoveThroughAlliedLand() throws {
        var s = tiny()
        s.territories[2].owner = "red"  // A(red) – B(blue) – C(red)
        var g = game(s)
        #expect(!g.connected(0, 2))
        s.setDisposition("red", "blue", .allies)
        g = game(s)
        #expect(g.connected(0, 2) && !g.connected(0, 1))
        g.phase = .fortify
        try g.fortify(from: 0, to: 2, count: 4)
        #expect(g.armies[2] == 7 && g.owner[1] == g.board.factionIndex["blue"])
    }

    @Test func computerNeverAttacksAlliesWhileOthersRemain() {
        #expect(firstTarget(star([("blue", .allies, 1), ("green", .competitors, 6)])) == "t-green")
        // Nothing but allies left: the alliance breaks down rather than stalling the game.
        #expect(firstTarget(star([("blue", .allies, 1), ("green", .allies, 1)])) != nil)
    }

    @Test func computerAttacksPartnersOnlyAsALastResort() {
        #expect(firstTarget(star([("blue", .partners, 1), ("green", .competitors, 6)])) == "t-green")
        #expect(firstTarget(star([("blue", .partners, 1), ("green", .allies, 1)])) == "t-blue")
    }

    @Test func computerPrefersEnemiesAtSimilarOdds() {
        #expect(firstTarget(star([("blue", .competitors, 4), ("green", .competitors, 3)])) == "t-green")
        #expect(firstTarget(star([("blue", .enemies, 4), ("green", .competitors, 3)])) == "t-blue")
        // Far worse odds still win out over a grudge.
        #expect(firstTarget(star([("blue", .enemies, 12), ("green", .competitors, 2)])) == "t-green")
    }

    @Test func alliedComputersPlayTheIPOBoardToAnEnd() {
        let i = Board(ipo).factionIndex
        for seed in 1...8 as ClosedRange<UInt64> {
            var g = GameState(scenario: ipo, setup: [], seed: seed, logging: false)
            var allyAttacks = 0
            while !g.isOver && g.round <= 300 {
                let before = g.owner
                ComputerPlayer.playTurn(&g)
                // Tesla never takes SpaceX land (or the reverse) while anyone else is still on the board.
                for t in before.indices where before[t] != g.owner[t] {
                    let pair = Set([before[t], g.owner[t]])
                    let others = g.owner.contains { $0 != i["tesla"]! && $0 != i["spacex"]! }
                    if pair == [i["tesla"]!, i["spacex"]!] && others { allyAttacks += 1 }
                }
            }
            #expect(allyAttacks == 0)
            #expect(g.isOver, "seed \(seed) ran past round 300")
        }
    }
}

@Suite struct DispositionGeometry {
    let ipo = builtIn("anthropic-ipo-credit-crunch")

    @Test func alliancesAndMatrixOrder() {
        let groups = ipo.alliances()
        #expect(groups.filter { $0.count > 1 }.map { Set($0) } == [["openai", "microsoft"], ["google", "waymo"], ["spacex", "tesla"]])
        #expect(groups.flatMap { $0 }.count == ipo.factions.count)
        let order = ipo.dispositionOrder()
        #expect(order.count == 13 && Set(order) == Set(ipo.factions.map(\.id)))
        #expect(order.suffix(2) == ["tsmc", "broadcom"])
        for g in groups where g.count > 1 {
            let at = g.map { order.firstIndex(of: $0)! }.sorted()
            #expect(at.last! - at.first! == g.count - 1, "\(g) sit side by side")
        }
        // Chains: A–B and B–C allies make one group of three.
        var s = tiny()
        s.factions.append(Faction(id: "green", name: "Green", shortName: "Green", color: "#00ff00"))
        s.setDisposition("red", "blue", .allies); s.setDisposition("blue", "green", .allies)
        #expect(s.alliances() == [["red", "blue", "green"], ["grey"]])
    }

    @Test func layoutDistanceFollowsDisposition() {
        let p = ipo.dispositionLayout(), b = Board(ipo), i = b.factionIndex
        #expect(p.count == 13)
        #expect(p.allSatisfy { (0...1.000001).contains($0.x) && (0...1.000001).contains($0.y) })
        #expect(p.map(\.x).min()! < 1e-9 && abs(p.map(\.x).max()! - 1) < 1e-9)   // long axis across, 0...1
        func dist(_ a: String, _ c: String) -> Double { hypot(p[i[a]!].x - p[i[c]!].x, p[i[a]!].y - p[i[c]!].y) }
        #expect(dist("tesla", "spacex") < dist("google", "spacex"))   // allies closer than partners
        #expect(dist("google", "spacex") < dist("openai", "spacex"))  // partners closer than enemies
        #expect(dist("anthropic", "google") < dist("anthropic", "nvidia"))
        var allies = 0.0, enemies = 0.0, a = 0.0, e = 0.0
        for x in 0..<13 { for y in 0..<13 where y > x {
            switch b.dispositions[x][y] { case .allies: allies += dist(ipo.factions[x].id, ipo.factions[y].id); a += 1
            case .enemies: enemies += dist(ipo.factions[x].id, ipo.factions[y].id); e += 1
            default: break }
        } }
        #expect(allies / a < enemies / e / 3)
        #expect(ipo.dispositionLayout().map(\.x) == p.map(\.x))   // deterministic
        #expect(tiny().dispositionLayout().count == 3)
    }
}

@Suite struct DispositionsOnOff {
    let ipo = builtIn("anthropic-ipo-credit-crunch")

    @Test func offIsTheSameBoardWithEveryPairCompetitors() {
        let off = ipo.withoutDispositions
        #expect(off.relations.isEmpty && off.validate().isEmpty)
        #expect(off.territories == ipo.territories && off.factions == ipo.factions && off.links == ipo.links)
        #expect(Board(off).dispositions.allSatisfy { $0.allSatisfy { $0 == .competitors } })
        #expect(SimulationConfig().useDispositions)
    }

    @Test func simulationOffPlaysTheStrippedBoard() {
        var c = SimulationConfig(maxRounds: 40, seed: 3)
        c.useDispositions = false
        for i in 0..<4 {
            let a = Simulator.play(ipo, config: c, index: i)
            let b = Simulator.play(ipo.withoutDispositions, config: SimulationConfig(maxRounds: 40, seed: 3), index: i)
            #expect(a.snapshots == b.snapshots && a.winner == b.winner)
        }
        // Same seeds, dispositions on: different games.
        let on = (0..<4).map { Simulator.play(ipo, config: SimulationConfig(maxRounds: 40, seed: 3), index: $0).snapshots }
        let off = (0..<4).map { Simulator.play(ipo, config: c, index: $0).snapshots }
        #expect(on != off)
    }

    @Test func comparisonCSV() async {
        let on = await Simulator.run(ipo, config: SimulationConfig(runs: 30, maxRounds: 20, seed: 5))
        let off = await Simulator.run(ipo, config: SimulationConfig(runs: 30, maxRounds: 20, seed: 5, useDispositions: false))
        let rows = SimulationResult.comparisonCSV(on: on, off: off).split(separator: "\n")
        #expect(rows.first == "faction,win_share_on,win_share_off,change_points,eliminated_on,eliminated_off")
        #expect(rows.count == on.players.count + 1)
        let spacex = rows.first { $0.hasPrefix("SpaceX") }!.split(separator: ",")
        let i = ipo.factions.firstIndex { $0.id == "spacex" }!
        #expect(Double(spacex[1])! == (on.winShare(i) * 10000).rounded() / 10000)
        #expect(Double(spacex[3])! == ((on.winShare(i) - off.winShare(i)) * 1000).rounded() / 10)
        #expect(spacex[0] == "\"SpaceX (incl. xAI)\"" || spacex[0] == "SpaceX (incl. xAI)")
    }
}

@Suite struct SecondReviewRegressions {
    @Test func gameWithNoPlayersDoesNotCrash() {
        var s = tiny()
        s.factions = []; s.relations = []
        let g = GameState(scenario: s, setup: [], seed: 1, logging: true)
        #expect(g.isOver && g.log.isEmpty)
    }

    @Test func alliesFightWhenOnlyNeutralsAreLeft() {
        // A(red, 50) – B(blue, ally, 1) – C(neutral, 500): nothing but an ally and a neutral, so the alliance breaks.
        var s = tiny()
        s.territories = [Territory(id: "a", name: "A", continent: "west", x: 0, y: 0, owner: "red", armies: 50),
                         Territory(id: "b", name: "B", continent: "west", x: 1, y: 0, owner: "blue", armies: 1),
                         Territory(id: "c", name: "C", continent: "east", x: 2, y: 0, owner: "grey", armies: 500)]
        s.links = [Link("a", "b"), Link("b", "c")]
        s.setDisposition("red", "blue", .allies)
        #expect(s.validate().isEmpty)
        var g = GameState(scenario: s, setup: [], seed: 1, logging: false)
        g.phase = .attack
        #expect(ComputerPlayer.foes(g, 0) == [false, true, true])
        #expect(ComputerPlayer.bestAttack(g).map { $0.1 } == 1)
        // With a third, non-allied player still on the board, the alliance holds.
        s.factions.append(Faction(id: "green", name: "Green", shortName: "Green", color: "#00ff00"))
        s.territories.append(Territory(id: "d", name: "D", continent: "east", x: 3, y: 0, owner: "green", armies: 2))
        s.links.append(Link("c", "d"))
        g = GameState(scenario: s, setup: [], seed: 1, logging: false)
        #expect(ComputerPlayer.foes(g, 0) == [false, false, true, true])
    }

    @Test func duplicateFactionIDsCountOnce() {
        var s = builtIn("anthropic-ipo-credit-crunch")
        s.factions.append(s.factions[0])
        #expect(!s.validate().isEmpty)
        let order = s.dispositionOrder()
        #expect(order.count == Set(order).count && order.count == 13)
    }

    @Test func labelsAreUniqueWhenShortNamesClash() {
        var s = builtIn("anthropic-ipo-credit-crunch")
        s.factions[1].shortName = s.factions[0].shortName
        let labels = s.factions.indices.map(s.label)
        #expect(Set(labels).count == labels.count)
        #expect(labels[0] == "Anthropic" && labels[1] == "OpenAI" && labels[2] == "Google")
        s.factions[1].name = s.factions[0].name
        #expect(Set(s.factions.indices.map(s.label)).count == s.factions.count)
    }
}

@Suite struct Strategies {
    /// Tiny, with Red and Blue given strategies and an edge.
    func board(red: (Weights, Regulation), blue: (Weights, Regulation), edge: Double) -> Scenario {
        var s = tiny()
        (s.factions[0].weights, s.factions[0].regulation) = red
        (s.factions[1].weights, s.factions[1].regulation) = blue
        s.strategyEdge = edge
        return s
    }

    @Test func pointsFollowThePositions() {
        func f(_ w: Weights, _ r: Regulation, neutral: Bool = false) -> Faction {
            Faction(id: "x", name: "X", shortName: "X", color: "#000000", isNeutral: neutral, weights: w, regulation: r)
        }
        #expect((f(.open, .fights).attackPoints, f(.open, .fights).defensePoints) == (2, 0))
        #expect((f(.closed, .seeks).attackPoints, f(.closed, .seeks).defensePoints) == (0, 2))
        #expect((f(.closed, .fights).attackPoints, f(.closed, .fights).defensePoints) == (1, 1))
        #expect((f(.mixed, .limited).attackPoints, f(.mixed, .limited).defensePoints) == (0, 0))
        #expect((f(.open, .seeks, neutral: true).attackPoints, f(.open, .seeks, neutral: true).defensePoints) == (0, 0))
    }

    @Test func ipoPlacementsAsAgreed() {
        let s = builtIn("anthropic-ipo-credit-crunch")
        let placed = Dictionary(uniqueKeysWithValues: s.factions.map { ($0.id, ($0.weights, $0.regulation)) })
        let want: [String: (Weights, Regulation)] = [
            "anthropic": (.closed, .seeks), "openai": (.closed, .seeks), "waymo": (.closed, .seeks),
            "spacex": (.closed, .limited), "tesla": (.closed, .limited), "microsoft": (.mixed, .seeks),
            "google": (.mixed, .limited), "meta": (.mixed, .limited), "amazon": (.open, .limited),
            "nvidia": (.open, .fights), "china": (.open, .fights), "tsmc": (.mixed, .limited), "broadcom": (.mixed, .limited)]
        for (id, p) in want { #expect(placed[id]! == p, "\(id)") }
        #expect(s.strategyEdge == 0.15 && s.hasStrategies)
        for s in builtIns { #expect(s.hasStrategies, "\(s.id)") }
    }

    @Test func olderFilesLoadAsNeutral() throws {
        var json = String(decoding: try ScenarioStore.encode(tiny()), as: UTF8.self)
        for key in ["weights", "regulation", "strategyEdge"] {
            json = json.split(separator: "\n").filter { !$0.contains("\"\(key)\"") }.joined(separator: "\n")
        }
        let s = try ScenarioStore.decode(Data(json.utf8))
        #expect(s.factions.allSatisfy { $0.weights == .mixed && $0.regulation == .limited })
        #expect(s.strategyEdge == Scenario.defaultStrategyEdge && !s.hasStrategies)
        let placed = board(red: (.open, .fights), blue: (.closed, .seeks), edge: 0.3)
        #expect(try ScenarioStore.decode(ScenarioStore.encode(placed)) == placed)
    }

    @Test func edgeRaisesTheTopDie() throws {
        // A certain edge: Red's top attack die and Blue's top defence die each gain 2, capped at 6.
        var g = game(board(red: (.open, .fights), blue: (.closed, .seeks), edge: 1))
        try g.place(0, g.reinforcements)
        let b = try g.attack(from: 0, to: 1, dice: 3)
        #expect(b.attackEdge == 2 && b.defendEdge == 2)
        #expect(b.attack[0] >= 3 && b.defend[0] >= 3)
        #expect(b.attack == b.attack.sorted(by: >))
    }

    @Test func noEdgeRollsExactlyAsBefore() throws {
        // Without points, or with the edge at 0, no extra random draws: the same seed gives the same dice.
        func roll(_ s: Scenario) throws -> Battle {
            var g = game(s); try g.place(0, g.reinforcements); return try g.attack(from: 0, to: 1, dice: 3)
        }
        let plain = try roll(tiny())
        #expect(try roll(board(red: (.closed, .limited), blue: (.open, .limited), edge: 0.5)) == plain)  // no attack or defence points used
        #expect(try roll(board(red: (.open, .fights), blue: (.closed, .seeks), edge: 0)) == plain)
        #expect(try roll(board(red: (.open, .fights), blue: (.closed, .seeks), edge: 0.5).withoutStrategies) == plain)
    }

    @Test func edgeShiftsTheOdds() throws {
        // Many single rolls of 3 dice against 2: attack points make the defender lose more, defence points fewer.
        func defenderLossShare(_ s: Scenario) throws -> Double {
            var lost = 0, total = 0
            for seed in 1...600 as ClosedRange<UInt64> {
                var g = game(s, seed: seed); g.armies[1] = 5
                try g.place(0, g.reinforcements)
                let b = try g.attack(from: 0, to: 1, dice: 3)
                lost += b.defenderLost; total += b.defenderLost + b.attackerLost
            }
            return Double(lost) / Double(total)
        }
        let base = try defenderLossShare(tiny())
        #expect(try defenderLossShare(board(red: (.open, .fights), blue: (.mixed, .limited), edge: 0.5)) > base + 0.03)
        #expect(try defenderLossShare(board(red: (.mixed, .limited), blue: (.closed, .seeks), edge: 0.5)) < base - 0.03)
    }

    @Test func computerWeighsTheEdge() {
        let g = game(board(red: (.open, .fights), blue: (.closed, .seeks), edge: 0.15))
        #expect(ComputerPlayer.strategyFactor(g, 0, 1) == 1)                       // +2 attack against +2 defence
        let h = game(board(red: (.open, .fights), blue: (.mixed, .limited), edge: 0.15))
        #expect(ComputerPlayer.strategyFactor(h, 0, 1) > 1 && ComputerPlayer.strategyFactor(h, 1, 0) == 1)
        let k = game(board(red: (.mixed, .limited), blue: (.closed, .seeks), edge: 0.15))
        #expect(ComputerPlayer.strategyFactor(k, 0, 1) < 1)
    }

    @Test func simulationOnOffAndOverride() async {
        let s = builtIn("anthropic-ipo-credit-crunch")
        #expect(!SimulationConfig(useStrategies: false).applied(to: s).hasStrategies)
        #expect(SimulationConfig(strategyEdge: 0.4).applied(to: s).strategyEdge == 0.4)
        #expect(SimulationConfig(strategyEdge: 7).applied(to: s).strategyEdge == 1)
        #expect(SimulationConfig(useDispositions: false, useStrategies: false).applied(to: s).relations.isEmpty)
        let on = await Simulator.run(s, config: SimulationConfig(runs: 60, maxRounds: 30, seed: 3))
        let off = await Simulator.run(s, config: SimulationConfig(runs: 60, maxRounds: 30, seed: 3, useStrategies: false))
        let again = await Simulator.run(s, config: SimulationConfig(runs: 60, maxRounds: 30, seed: 3, useStrategies: false))
        #expect(on.games == 60 && off.games == 60)
        #expect(on.outrightWins != off.outrightWins || on.capLeads != off.capLeads)
        #expect(off.outrightWins == again.outrightWins && off.lengths == again.lengths)   // still reproducible
        #expect(SimulationResult.comparisonCSV(on: on, off: off).hasPrefix("faction,win_share_on,win_share_off"))
    }

    @Test func edgeMustBeAChance() {
        var s = tiny(); s.strategyEdge = 1.5
        #expect(s.validate().contains("The strategy edge must be between 0% and 100%."))
        s.strategyEdge = -0.1
        #expect(!s.validate().isEmpty)
        s.strategyEdge = 0.5
        #expect(s.validate().isEmpty)
    }
}
