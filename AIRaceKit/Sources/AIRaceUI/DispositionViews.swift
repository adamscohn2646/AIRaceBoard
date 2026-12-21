import SwiftUI
import AIRaceCore

extension Disposition {
    var color: Color {
        switch self {
        case .allies: Color(hex: "#1D9E75")
        case .partners: Color(hex: "#378ADD")
        case .competitors: Color(hex: "#8A929C")
        case .enemies: Color(hex: "#E24B4A")
        }
    }

    /// The tie drawn between two players. Competitors, the default, draws nothing.
    var stroke: StrokeStyle? {
        switch self {
        case .allies: StrokeStyle(lineWidth: 4, lineCap: .round)
        case .partners: StrokeStyle(lineWidth: 1.5, lineCap: .round)
        case .competitors: nil
        case .enemies: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 4])
        }
    }
}

/// What the disposition views derive from a scenario. Built once per scenario, not on every redraw:
/// the layout alone is 400 rounds of stress majorization.
struct DispositionGeometry {
    let scenario: Scenario
    let board: Board
    let layout: [(x: Double, y: Double)]
    let alliances: [[String]]

    init(_ s: Scenario) {
        scenario = s; board = Board(s); layout = s.dispositionLayout(); alliances = s.alliances()
    }
}

/// The Dispositions tab: a distance graph, one player's rings, or the matrix of every pair.
struct DispositionsPanel: View {
    let scenario: Scenario
    enum Mode: String, CaseIterable { case graph = "Graph", player = "Player", matrix = "Matrix" }
    @State private var mode = Mode.graph
    @State private var focus: String?
    @State private var geometry: DispositionGeometry?

    /// The player in the middle of the rings: the one picked, if this scenario has it, else the first.
    private var focusID: String { Self.focusID(focus, in: scenario) }

    static func focusID(_ picked: String?, in s: Scenario) -> String {
        picked.flatMap { s.faction($0)?.id } ?? s.factions.first?.id ?? ""
    }

    var body: some View {
        Tile {
            CardTitle(scenario: scenario, title: "Dispositions")
            Picker("View", selection: $mode) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).frame(maxWidth: 360)
            Text(caption).font(.footnote).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            let geo = geometry.flatMap { $0.scenario == scenario ? $0 : nil } ?? DispositionGeometry(scenario)
            switch mode {
            case .graph:
                DispositionGraph(geometry: geo) { focus = $0; mode = .player }
            case .player:
                PlayerRings(geometry: geo, focus: Binding(get: { focusID }, set: { focus = $0 }))
            case .matrix:
                DispositionMatrix(scenario: scenario)
            }
            DispositionLegend()
            Text("Computer players never attack Allies (until only Allies are left) and move armies through their land; attack Partners only when no one else can be attacked; and prefer Enemies as targets when the odds are similar.")
                .font(.footnote).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: scenario, initial: true) { _, s in geometry = DispositionGeometry(s) }
    }

    private var caption: String {
        switch mode {
        case .graph: "Allies pull together and enemies push apart. Shading marks each alliance; ties to neutrals are faded. Tap a player to see where they stand."
        case .player: "Everyone else sits on a ring by how this player regards them, from Allies in the middle to Enemies at the edge. Tap a player to move them to the middle."
        case .matrix: "Every pair once, with alliances side by side. A: Allies, P: Partners, E: Enemies. Pale squares are Competitors."
        }
    }
}

struct DispositionLegend: View {
    var body: some View {
        // One row when it fits, otherwise two.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { ForEach(Disposition.allCases, id: \.self, content: item) }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow { item(.allies); item(.partners) }
                GridRow { item(.competitors); item(.enemies) }
            }
        }
    }

    private func item(_ d: Disposition) -> some View {
        HStack(spacing: 6) {
            Canvas { ctx, size in
                var p = Path(); p.move(to: CGPoint(x: 1, y: size.height / 2)); p.addLine(to: CGPoint(x: size.width - 1, y: size.height / 2))
                ctx.stroke(p, with: .color(d.color), style: d.stroke ?? StrokeStyle(lineWidth: 1.5))
            }
            .frame(width: 22, height: 8)
            Text(d == .competitors ? "Competitors (default)" : d.title).font(.caption).foregroundStyle(Theme.muted).fixedSize()
        }
    }
}

/// Draws a player: a dot in its colour and its short name underneath.
private func drawPlayer(_ f: Faction, at p: CGPoint, radius r: CGFloat, in ctx: inout GraphicsContext, bold: Bool = false) {
    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(Theme.color(f)))
    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(Theme.background), lineWidth: 2)
    ctx.draw(Text(f.shortName).font(.system(size: bold ? 14 : 12, weight: bold ? .bold : .semibold)).foregroundStyle(Theme.text),
             at: CGPoint(x: p.x, y: p.y + r + 3), anchor: .top)
}

private func tie(_ d: Disposition, _ a: CGPoint, _ b: CGPoint, in ctx: inout GraphicsContext, opacity: Double = 1) {
    guard let s = d.stroke else { return }
    var p = Path(); p.move(to: a); p.addLine(to: b)
    ctx.stroke(p, with: .color(d.color.opacity(opacity)), style: s)
}

/// The player nearest a tap, if it is close enough to a dot.
private func hit(_ points: [CGPoint], _ at: CGPoint) -> Int? {
    guard let i = points.indices.min(by: { hypot(points[$0].x - at.x, points[$0].y - at.y) < hypot(points[$1].x - at.x, points[$1].y - at.y) })
    else { return nil }
    return hypot(points[i].x - at.x, points[i].y - at.y) < 28 ? i : nil
}

/// Distance graph: positions from `Scenario.dispositionLayout`, alliances shaded, ties drawn by disposition.
struct DispositionGraph: View {
    let geometry: DispositionGeometry
    var onSelect: (String) -> Void = { _ in }
    private var scenario: Scenario { geometry.scenario }

    var body: some View {
        let layout = geometry.layout, board = geometry.board
        Canvas { ctx, size in
            let pts = fit(layout, size)
            let shade = min(70, max(40, size.width * 0.1))
            for group in geometry.alliances where group.count > 1 {
                ctx.drawLayer { layer in
                    layer.opacity = 0.16
                    Blob.draw(group.compactMap { board.factionIndex[$0] }.map { pts[$0] }, in: &layer, color: Disposition.allies.color, padding: shade)
                }
            }
            for i in pts.indices { for j in pts.indices where j > i {
                let neutral = scenario.factions[i].isNeutral || scenario.factions[j].isNeutral
                tie(board.dispositions[i][j], pts[i], pts[j], in: &ctx, opacity: neutral ? 0.22 : 0.9)
            } }
            for (i, f) in scenario.factions.enumerated() { drawPlayer(f, at: pts[i], radius: 10, in: &ctx) }
        }
        .aspectRatio(aspect(layout), contentMode: .fit)
        .frame(maxWidth: 900, maxHeight: 640)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { v in
            if let i = hit(fit(layout, lastSize), v.location) { onSelect(scenario.factions[i].id) }
        })
        .onGeometryChange(for: CGSize.self) { $0.size } action: { lastSize = $0 }
        .frame(maxWidth: .infinity)  // centred; taps and size above are the canvas's own
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(scenario))
    }

    @State private var lastSize = CGSize(width: 600, height: 400)

    /// The canvas shape follows the layout's, so the players fill it on a phone as well as a wide window.
    private func aspect(_ l: [(x: Double, y: Double)]) -> CGFloat {
        guard let h = l.map(\.y).max(), h > 0 else { return 1.5 }
        return min(1.8, max(0.9, 1 / h))
    }

    /// Fits the layout into the canvas, leaving room for dots, names and alliance shading.
    private func fit(_ l: [(x: Double, y: Double)], _ size: CGSize) -> [CGPoint] {
        guard !l.isEmpty else { return [] }
        let w = l.map(\.x).max()! - l.map(\.x).min()!, h = l.map(\.y).max()! - l.map(\.y).min()!
        let mx: CGFloat = 44, my: CGFloat = 28
        let s = min((size.width - 2 * mx) / max(w, 1e-6), (size.height - 2 * my - 16) / max(h, 1e-6))
        let ox = (size.width - w * s) / 2 - l.map(\.x).min()! * s, oy = (size.height - 16 - h * s) / 2 - l.map(\.y).min()! * s
        return l.map { CGPoint(x: ox + $0.x * s, y: oy + $0.y * s) }
    }
}

/// One player in the middle; everyone else on a ring by how that player regards them.
struct PlayerRings: View {
    let geometry: DispositionGeometry
    @Binding var focus: String
    @State private var lastSize = CGSize(width: 600, height: 600)
    private var scenario: Scenario { geometry.scenario }

    var body: some View {
        if scenario.factions.isEmpty {
            Text("This scenario has no players.").foregroundStyle(Theme.muted)
        } else {
            rings
        }
    }

    private var rings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Player", selection: $focus) { ForEach(scenario.factions) { Text($0.name).tag($0.id) } }
                .pickerStyle(.menu).fixedSize()
            Canvas { ctx, size in
                let p = place(size)
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                for (d, r) in rings(size) {
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(d.color.opacity(0.45)),
                               style: StrokeStyle(lineWidth: 1, dash: d == .enemies ? [6, 4] : []))
                    ctx.draw(Text(d.title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1).foregroundStyle(d.color),
                             at: CGPoint(x: c.x, y: c.y - r + 4), anchor: .top)
                }
                for (i, pt) in p where i != center { tie(board.dispositions[center][i], c, pt, in: &ctx, opacity: 0.35) }
                for (i, pt) in p { drawPlayer(scenario.factions[i], at: pt, radius: i == center ? 14 : 9, in: &ctx, bold: i == center) }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 640)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { v in
                let p = place(lastSize)
                if let k = hit(p.map(\.1), v.location) { focus = scenario.factions[p[k].0].id }
            })
            .onGeometryChange(for: CGSize.self) { $0.size } action: { lastSize = $0 }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLine)
        }
    }

    private var board: Board { geometry.board }
    private var center: Int { board.factionIndex[focus] ?? 0 }

    private func rings(_ size: CGSize) -> [(Disposition, CGFloat)] {
        let r = min(size.width, size.height) / 2 - 28
        return [(.allies, r * 0.26), (.partners, r * 0.5), (.competitors, r * 0.74), (.enemies, r * 0.97)]
    }

    /// Every player's position: the focus in the middle, the rest spread evenly round their ring.
    private func place(_ size: CGSize) -> [(Int, CGPoint)] {
        let c = CGPoint(x: size.width / 2, y: size.height / 2), b = board
        var out = [(center, c)]
        for (k, (d, r)) in rings(size).enumerated() {
            let who = scenario.factions.indices.filter { $0 != center && b.dispositions[center][$0] == d }
            for (n, i) in who.enumerated() {
                // Leave the top of each ring for its name, start just right of it (a lone player sits upper right, clear of the
                // centre name), and stagger rings so names on neighbouring rings don't line up.
                let gap = 0.65, stagger = (Double(k % 2) - 0.5) * 0.3
                let a = -Double.pi / 2 + gap + (Double(n) + 0.15) / Double(who.count) * (2 * .pi - 2 * gap) + stagger
                out.append((i, CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)))
            }
        }
        return out
    }

    private var accessibilityLine: String {
        let f = scenario.factions[center]
        return "\(f.name): " + [Disposition.allies, .partners, .enemies].map { d in
            let who = scenario.factions.indices.filter { $0 != center && board.dispositions[center][$0] == d }.map { scenario.factions[$0].shortName }
            return "\(d.title) \(who.isEmpty ? "none" : who.joined(separator: ", "))"
        }.joined(separator: "; ") + ". Everyone else: Competitors."
    }
}

/// Every pair once: the lower-left triangle of the matrix, rows and columns in alliance order.
struct DispositionMatrix: View {
    let scenario: Scenario
    /// Set when rendering an image, where the view can't measure itself.
    var width: CGFloat?
    @State private var measured: CGFloat = 600

    private let labelWidth: CGFloat = 92, top: CGFloat = 70, right: CGFloat = 60

    var body: some View {
        let order = scenario.dispositionOrder().compactMap { scenario.faction($0) }
        let n = order.count
        let w = width ?? measured
        let s = min(38, max(22, (w - labelWidth - right) / CGFloat(max(1, n - 1))))
        let size = CGSize(width: labelWidth + CGFloat(max(1, n - 1)) * s + right, height: top + CGFloat(max(1, n - 1)) * s + 4)
        let grid = Canvas { ctx, _ in
                for r in 1..<max(1, n) {
                    let y = top + CGFloat(r - 1) * s
                    ctx.draw(Text(order[r].shortName).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text),
                             at: CGPoint(x: labelWidth - 8, y: y + s / 2), anchor: .trailing)
                    for c in 0..<r {
                        let d = scenario.disposition(order[r].id, order[c].id)
                        let rect = CGRect(x: labelWidth + CGFloat(c) * s + 1, y: y + 1, width: s - 2, height: s - 2)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(d.color.opacity(d == .competitors ? 0.16 : 0.85)))
                        if d != .competitors {
                            ctx.draw(Text(String(d.title.prefix(1))).font(.system(size: 12, weight: .bold)).foregroundStyle(.white),
                                     at: CGPoint(x: rect.midX, y: rect.midY))
                        }
                    }
                }
                // Column names run up the diagonal, above the first square of each column.
                for c in 0..<max(0, n - 1) {
                    var l = ctx
                    l.translateBy(x: labelWidth + CGFloat(c) * s + s / 2, y: top + CGFloat(c) * s - 4)
                    l.rotate(by: .degrees(-45))
                    l.draw(Text(order[c].shortName).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text),
                           at: .zero, anchor: .leading)
                }
            }
            .frame(width: size.width, height: size.height)
        Group {
            // Images can't render a scroll view, so an export draws the grid directly at its fixed width.
            if width != nil {
                grid
            } else {
                ScrollView(.horizontal) { grid }
                    .scrollDisabled(size.width <= w + 1)
                    .frame(height: size.height)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { measured = $0 }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(scenario))
    }
}

/// The non-default pairs in words, for VoiceOver.
private func accessibilitySummary(_ s: Scenario) -> String {
    let groups = [Disposition.allies, .partners, .enemies].compactMap { d -> String? in
        let pairs = s.relations.filter { $0.disposition == d }
            .map { "\(s.faction($0.a)?.shortName ?? $0.a) and \(s.faction($0.b)?.shortName ?? $0.b)" }
        return pairs.isEmpty ? nil : "\(d.title): " + pairs.joined(separator: ", ")
    }
    return (groups.isEmpty ? ["Every pair are Competitors"] : groups + ["every other pair are Competitors"]).joined(separator: ". ") + "."
}

/// The image export: the graph and the matrix on one card.
struct DispositionsExportCard: View {
    let scenario: Scenario
    var body: some View {
        Tile {
            CardTitle(scenario: scenario, title: "Dispositions")
            DispositionGraph(geometry: DispositionGeometry(scenario))
            DispositionMatrix(scenario: scenario, width: 1060)
            DispositionLegend()
        }
    }
}
