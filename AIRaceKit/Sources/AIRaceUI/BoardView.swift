import SwiftUI
import AIRaceCore

/// How a territory should be marked on the board.
enum Mark { case selected, target, dimmed }

/// Draws a scenario as the published board: continent blobs, borders, army tokens and labels.
/// Interaction is reported in board coordinates so the game and the editor share it.
struct BoardCanvas: View {
    let scenario: Scenario
    var marks: [String: Mark] = [:]
    var onTap: ((String?, CGPoint) -> Void)?
    /// When set, drags move things: (territory id or "label:<continent id>", new board point).
    var onDrag: ((String, CGPoint) -> Void)?

    static let radius = 22.0
    @State private var dragging: String?

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / scenario.width, geo.size.height / scenario.height)
            Canvas { ctx, _ in
                ctx.scaleBy(x: s, y: s)
                draw(&ctx)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { v in
                let p = CGPoint(x: v.location.x / s, y: v.location.y / s)
                onTap?(hit(p, s), p)
            }, isEnabled: onTap != nil && onDrag == nil)
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let p = CGPoint(x: v.location.x / s, y: v.location.y / s)
                if dragging == nil { dragging = hit(CGPoint(x: v.startLocation.x / s, y: v.startLocation.y / s), s) ?? labelHit(p).map { "label:\($0)" } ?? "" }
                if let d = dragging, !d.isEmpty, hypot(v.translation.width, v.translation.height) > 2 { onDrag?(d, clamp(p)) }
            }.onEnded { v in
                let p = CGPoint(x: v.location.x / s, y: v.location.y / s)
                if hypot(v.translation.width, v.translation.height) <= 2 { onTap?(hit(p, s), p) }
                dragging = nil
            }, isEnabled: onDrag != nil)
        }
        .aspectRatio(scenario.width / scenario.height, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(scenario.name) board")
    }

    /// The territory under a board point. At small scales the target grows so it stays about 22 points wide on screen.
    func hit(_ p: CGPoint, _ scale: CGFloat) -> String? {
        let reach = max(Self.radius + 10, 22 / max(scale, 0.01))
        return scenario.territories.min { dist($0, p) < dist($1, p) }.flatMap { dist($0, p) <= reach ? $0.id : nil }
    }

    private func labelHit(_ p: CGPoint) -> String? {
        scenario.continents.first { p.x >= $0.labelX - 10 && p.x <= $0.labelX + 220 && p.y >= $0.labelY - 16 && p.y <= $0.labelY + 30 }?.id
    }

    private func dist(_ t: Territory, _ p: CGPoint) -> Double { hypot(t.x - p.x, t.y - p.y) }
    private func clamp(_ p: CGPoint) -> CGPoint { CGPoint(x: min(max(p.x, 10), scenario.width - 10), y: min(max(p.y, 10), scenario.height - 10)) }

    // MARK: Drawing

    private func draw(_ ctx: inout GraphicsContext) {
        let pos = Dictionary(uniqueKeysWithValues: scenario.territories.map { ($0.id, CGPoint(x: $0.x, y: $0.y)) })
        let cont = Dictionary(uniqueKeysWithValues: scenario.territories.map { ($0.id, $0.continent) })

        ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: scenario.width, height: scenario.height), cornerRadius: 16), with: .color(Theme.panel))

        for c in scenario.continents {
            let pts = hull(scenario.territories.filter { $0.continent == c.id }.map { CGPoint(x: $0.x, y: $0.y) })
            guard let first = pts.first else { continue }
            var path = Path()
            path.move(to: first); pts.dropFirst().forEach { path.addLine(to: $0) }; path.closeSubpath()
            ctx.fill(path, with: .color(Theme.hull))
            ctx.stroke(path, with: .color(Theme.hull), style: StrokeStyle(lineWidth: 112, lineCap: .round, lineJoin: .round))
        }
        for c in scenario.continents {
            ctx.draw(Text(c.name.uppercased()).font(.system(size: 14, weight: .bold)).tracking(1.6).foregroundStyle(Theme.text),
                     at: CGPoint(x: c.labelX, y: c.labelY), anchor: .topLeading)
            ctx.draw(Text(c.subtitle).font(.system(size: 14)).foregroundStyle(Theme.muted),
                     at: CGPoint(x: c.labelX, y: c.labelY + 19), anchor: .topLeading)
        }

        for l in scenario.links {
            guard let a = pos[l.a], let b = pos[l.b] else { continue }
            var path = Path()
            if abs(a.x - b.x) > scenario.width / 2 {
                let (left, right) = a.x < b.x ? (a, b) : (b, a)
                let midY = (left.y + right.y) / 2
                path.move(to: left); path.addLine(to: CGPoint(x: 0, y: midY))
                path.move(to: right); path.addLine(to: CGPoint(x: scenario.width, y: midY))
            } else {
                path.move(to: a); path.addLine(to: b)
            }
            let cross = cont[l.a] != cont[l.b]
            ctx.stroke(path, with: .color(Theme.line.opacity(0.9)), style: StrokeStyle(lineWidth: 1.4, dash: cross ? [5, 4] : []))
        }

        let factions = Dictionary(uniqueKeysWithValues: scenario.factions.map { ($0.id, $0) })
        for t in scenario.territories {
            let f = factions[t.owner]
            let mark = marks[t.id]
            let r = Self.radius
            let rect = CGRect(x: t.x - r, y: t.y - r, width: 2 * r, height: 2 * r)
            ctx.opacity = mark == .dimmed ? 0.35 : 1
            ctx.fill(Path(ellipseIn: rect), with: .color(Theme.color(f)))
            if mark == .selected {
                ctx.stroke(Path(ellipseIn: rect.insetBy(dx: -5, dy: -5)), with: .color(.white), lineWidth: 3.5)
            } else if mark == .target {
                ctx.stroke(Path(ellipseIn: rect.insetBy(dx: -5, dy: -5)), with: .color(Theme.accent), style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
            }
            ctx.draw(Text("\(t.armies)").font(.system(size: 20, weight: .bold)).foregroundStyle(.white), at: CGPoint(x: t.x, y: t.y))
            ctx.draw(Text(t.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text), at: CGPoint(x: t.x, y: t.y + r + 4), anchor: .top)
            ctx.draw(Text(t.brand ?? f?.shortName ?? "").font(.system(size: 12)).foregroundStyle(Theme.muted), at: CGPoint(x: t.x, y: t.y + r + 21), anchor: .top)
            ctx.opacity = 1
        }
    }

    /// Andrew's monotone chain convex hull.
    private func hull(_ p: [CGPoint]) -> [CGPoint] {
        let pts = p.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        guard pts.count > 2 else { return pts }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [CGPoint] = [], upper: [CGPoint] = []
        for q in pts { while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], q) <= 0 { lower.removeLast() }; lower.append(q) }
        for q in pts.reversed() { while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], q) <= 0 { upper.removeLast() }; upper.append(q) }
        return Array(lower.dropLast() + upper.dropLast())
    }
}

/// The board with zoom controls; pinch or use the buttons. Scrolls when zoomed in.
struct ZoomableBoard: View {
    let scenario: Scenario
    var marks: [String: Mark] = [:]
    var onTap: ((String?, CGPoint) -> Void)?
    var onDrag: ((String, CGPoint) -> Void)?
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0

    var body: some View {
        GeometryReader { geo in
            let z = min(max(zoom * pinch, 1), 4)
            let fit = min(geo.size.width / scenario.width, geo.size.height / scenario.height)
            ScrollView([.horizontal, .vertical]) {
                BoardCanvas(scenario: scenario, marks: marks, onTap: onTap, onDrag: onDrag)
                    .frame(width: scenario.width * fit * z, height: scenario.height * fit * z)
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height)
            }
            .scrollIndicators(z > 1 ? .automatic : .hidden)
            .simultaneousGesture(MagnifyGesture().updating($pinch) { v, s, _ in s = v.magnification }
                .onEnded { v in zoom = min(max(zoom * v.magnification, 1), 4) })
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 0) {
                    zoomButton("minus.magnifyingglass", "Zoom out") { zoom = max(1, zoom / 1.4) }
                    zoomButton("arrow.up.left.and.down.right.magnifyingglass", "Fit board") { zoom = 1 }
                    zoomButton("plus.magnifyingglass", "Zoom in") { zoom = min(4, zoom * 1.4) }
                }
                .background(.ultraThinMaterial, in: Capsule())
                .padding(10)
            }
        }
        .aspectRatio(scenario.width / scenario.height, contentMode: .fit)
    }

    private func zoomButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 34, height: 30) }
            .buttonStyle(.plain).foregroundStyle(Theme.text).accessibilityLabel(label)
    }
}

/// Header line over the board: "STATE OF PLAY, date", title and the three rules.
struct BoardHeader: View {
    let scenario: Scenario
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: scenario.date.isEmpty ? "State of play" : "State of play, \(scenario.date)")
            Text("AI Race Board").font(.title.bold()).foregroundStyle(Theme.text)
            Text(scenario.name).font(.headline).foregroundStyle(Theme.muted)
            Text(scenario.summary)
                .font(.footnote).foregroundStyle(Theme.muted)
        }
    }
}

/// Coloured dots for every faction on the board.
struct Legend: View {
    let scenario: Scenario
    var body: some View {
        FlowLayout(spacing: 14) {
            ForEach(scenario.factions) { f in
                HStack(spacing: 6) { Dot(color: Theme.color(f)); Text(f.name).font(.footnote).foregroundStyle(Theme.text) }
            }
        }
    }
}

/// Header, board and legend in one card: the "ai-race-board.png" layout.
struct BoardCard: View {
    let scenario: Scenario
    var body: some View {
        Tile {
            BoardHeader(scenario: scenario)
            BoardCanvas(scenario: scenario)
            Legend(scenario: scenario)
        }
    }
}

/// Wraps children onto new lines, like the legend in the images.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in rows(bounds.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var pts: [CGPoint] = [], x = 0.0, y = 0.0, rowH = 0.0, maxX = 0.0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowH + spacing / 2; rowH = 0 }
            pts.append(CGPoint(x: x, y: y)); x += s.width + spacing; rowH = max(rowH, s.height); maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowH), pts)
    }
}
