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
    /// When set, drags move things: (territory id or "label:<continent id>", new position of its anchor in board points).
    var onDrag: ((String, CGPoint) -> Void)?
    /// Called when a move-drag finishes.
    var onDragEnd: (() -> Void)?
    /// In move mode, true while a drag that started on empty space is under way (the zoomed board pans instead).
    var onPan: ((Bool) -> Void)?

    static let radius = 22.0
    @State private var dragging: String?
    /// Where inside the dragged item it was grabbed, so it doesn't jump to the pointer.
    @State private var grab = CGSize.zero

    private var size: CGSize { scenario.boardSize }

    var body: some View {
        GeometryReader { geo in
            let s = max(0.0001, min(geo.size.width / size.width, geo.size.height / size.height))
            let board = { (q: CGPoint) in CGPoint(x: q.x / s, y: q.y / s) }
            Canvas { ctx, _ in
                ctx.scaleBy(x: s, y: s)
                draw(&ctx)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { v in
                let p = board(v.location)
                onTap?(hit(p, s), p)
            }, isEnabled: onTap != nil && onDrag == nil)
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                if dragging == nil { begin(at: board(v.startLocation), scale: s) }
                guard let d = dragging, hypot(v.translation.width, v.translation.height) > 2 else { return }
                let p = board(v.location)
                if !d.isEmpty { onDrag?(d, clamp(CGPoint(x: p.x - grab.width, y: p.y - grab.height))) }
            }.onEnded { v in
                let p = board(v.location)
                if hypot(v.translation.width, v.translation.height) <= 2 { onTap?(hit(p, s), p) }
                else if dragging?.isEmpty == false { onDragEnd?() }
                if dragging?.isEmpty == true { onPan?(false) }
                dragging = nil
            }, isEnabled: onDrag != nil)
        }
        .aspectRatio(size.width / size.height, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(scenario.name) board")
    }

    /// The territory under a board point. At small scales the target grows so it stays about 22 points wide on screen.
    func hit(_ p: CGPoint, _ scale: CGFloat) -> String? {
        let reach = max(Self.radius + 10, 22 / max(scale, 0.01))
        return scenario.territories.min { dist($0, p) < dist($1, p) }.flatMap { dist($0, p) <= reach ? $0.id : nil }
    }

    /// Picks what a drag starting at `start` moves: a territory, a continent label, or nothing (a pan).
    private func begin(at start: CGPoint, scale: CGFloat) {
        if let id = hit(start, scale), let t = scenario.territory(id) {
            dragging = id; grab = CGSize(width: start.x - t.x, height: start.y - t.y)
        } else if let id = labelHit(start), let c = scenario.continent(id) {
            dragging = "label:\(id)"; grab = CGSize(width: start.x - c.labelX, height: start.y - c.labelY)
        } else {
            dragging = ""; grab = .zero
            onPan?(true)
        }
    }

    private func labelHit(_ p: CGPoint) -> String? {
        scenario.continents.first { p.x >= $0.labelX - 10 && p.x <= $0.labelX + 220 && p.y >= $0.labelY - 16 && p.y <= $0.labelY + 30 }?.id
    }

    private func dist(_ t: Territory, _ p: CGPoint) -> Double { hypot(t.x - p.x, t.y - p.y) }
    private func clamp(_ p: CGPoint) -> CGPoint { CGPoint(x: min(max(p.x, 10), size.width - 10), y: min(max(p.y, 10), size.height - 10)) }

    // MARK: Drawing

    private func draw(_ ctx: inout GraphicsContext) {
        // First wins on duplicate ids, so a board with validation errors still draws and can be fixed in the editor.
        let pos = Dictionary(scenario.territories.map { ($0.id, CGPoint(x: $0.x, y: $0.y)) }, uniquingKeysWith: { a, _ in a })
        let cont = Dictionary(scenario.territories.map { ($0.id, $0.continent) }, uniquingKeysWith: { a, _ in a })

        ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 16), with: .color(Theme.panel))

        for c in scenario.continents {
            Blob.draw(scenario.territories.filter { $0.continent == c.id }.map { CGPoint(x: $0.x, y: $0.y) },
                      in: &ctx, color: Theme.hull, padding: 112)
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
            if abs(a.x - b.x) > size.width / 2 {
                let (left, right) = a.x < b.x ? (a, b) : (b, a)
                let midY = (left.y + right.y) / 2
                path.move(to: left); path.addLine(to: CGPoint(x: 0, y: midY))
                path.move(to: right); path.addLine(to: CGPoint(x: size.width, y: midY))
            } else {
                path.move(to: a); path.addLine(to: b)
            }
            let cross = cont[l.a] != cont[l.b]
            ctx.stroke(path, with: .color(Theme.line.opacity(0.9)), style: StrokeStyle(lineWidth: 1.4, dash: cross ? [5, 4] : []))
        }

        let factions = Dictionary(scenario.factions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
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
}

extension Scenario {
    /// Board width and height for drawing: at least 1 and finite, so scales stay finite on bad data.
    var boardSize: CGSize {
        func clean(_ v: Double) -> Double { v.isFinite ? max(1, v) : 1 }
        return CGSize(width: clean(width), height: clean(height))
    }
}

/// A rounded region around points: their convex hull, filled and stroked with a wide round pen.
enum Blob {
    static func draw(_ points: [CGPoint], in ctx: inout GraphicsContext, color: Color, padding: CGFloat) {
        let pts = hull(points)
        guard let first = pts.first else { return }
        var path = Path()
        // One point: a zero-length segment, which the round-capped stroke draws as a blob.
        path.move(to: first); (pts.count > 1 ? Array(pts.dropFirst()) : [first]).forEach { path.addLine(to: $0) }; path.closeSubpath()
        ctx.fill(path, with: .color(color))
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: padding, lineCap: .round, lineJoin: .round))
    }

    /// Andrew's monotone chain convex hull.
    static func hull(_ p: [CGPoint]) -> [CGPoint] {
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
    var onDragEnd: (() -> Void)?
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0
    @State private var position = ScrollPosition()
    @State private var scroll: ScrollGeometry?
    /// Scroll offset when a move-mode pan began on empty space; nil when not panning.
    @State private var panFrom: CGPoint?
    @State private var panning = false

    var body: some View {
        GeometryReader { geo in
            let z = min(max(zoom * pinch, 1), 4)
            let w = scenario.boardSize.width, h = scenario.boardSize.height
            let fit = min(geo.size.width / w, geo.size.height / h)
            ScrollView([.horizontal, .vertical]) {
                BoardCanvas(scenario: scenario, marks: marks, onTap: onTap, onDrag: onDrag, onDragEnd: onDragEnd,
                            onPan: { panning = $0; if !$0 { panFrom = nil } })
                    .frame(width: w * fit * z, height: h * fit * z)
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, g in scroll = g }
            // Move mode takes one-finger drags for itself; a drag that starts on empty space scrolls the board instead.
            .simultaneousGesture(DragGesture(minimumDistance: 2).onChanged { v in
                guard panning, let g = scroll else { return }
                let from = panFrom ?? g.contentOffset
                panFrom = from
                let maxX = max(0, g.contentSize.width - g.containerSize.width), maxY = max(0, g.contentSize.height - g.containerSize.height)
                position.scrollTo(point: CGPoint(x: min(max(from.x - v.translation.width, 0), maxX), y: min(max(from.y - v.translation.height, 0), maxY)))
            }.onEnded { _ in panFrom = nil }, isEnabled: onDrag != nil)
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
        .aspectRatio(scenario.boardSize.width / scenario.boardSize.height, contentMode: .fit)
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
