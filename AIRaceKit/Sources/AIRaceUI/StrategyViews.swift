import SwiftUI
import AIRaceCore

/// The Strategies tab and strategies.png: every player placed on a 3×3 grid of weights against regulation.
struct StrategiesCard: View {
    let scenario: Scenario
    private var players: [Faction] { scenario.factions.filter { !$0.isNeutral } }

    var body: some View {
        Tile {
            CardTitle(scenario: scenario, title: "Strategies")
            Text(caption).font(.footnote).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                EqualColumns(label: Self.rowLabelWidth) {
                    Color.clear
                    ForEach(Weights.allCases, id: \.self) { w in
                        Eyebrow(text: w.title + " weights").multilineTextAlignment(.center).frame(maxWidth: .infinity)
                    }
                }
                ForEach(Regulation.allCases, id: \.self) { r in
                    EqualColumns(label: Self.rowLabelWidth) {
                        // "Seeks" over a small "capture": "Seeks capture" in eyebrow caps breaks mid-word on a phone.
                        VStack(alignment: .trailing, spacing: 2) {
                            Eyebrow(text: r == .limited ? "Limited" : r == .seeks ? "Seeks" : "Fights")
                            if r != .limited { Text("capture").font(.caption2).foregroundStyle(Theme.muted) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        ForEach(Weights.allCases, id: \.self) { w in
                            StrategyCell(weights: w, regulation: r, players: players.filter { $0.weights == w && $0.regulation == r }, scenario: scenario)
                        }
                    }
                }
            }
            Text("Neutrals have no strategy. Computer players count the edges when weighing an attack.")
                .font(.footnote).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    static let rowLabelWidth: CGFloat = 60

    private var caption: String {
        guard scenario.strategyEdge > 0 else { return "The strategy edge is 0%, so strategies don't change the dice." }
        let pct = Int((scenario.strategyEdge * 100).rounded())
        return "Each point is a \(pct)% chance per roll to add 1 to the top die (6 at most). Closed weights and Seeks capture help defense; Open weights and Fights capture help attacks."
    }
}

/// One square of the grid: its edge, tinted red for attack and blue for defense, and the players in it.
struct StrategyCell: View {
    let weights: Weights
    let regulation: Regulation
    let players: [Faction]
    let scenario: Scenario

    private var probe: Faction { Faction(id: "", name: "", shortName: "", color: "", weights: weights, regulation: regulation) }

    var body: some View {
        let p = probe
        VStack(alignment: .leading, spacing: 6) {
            Text(Self.edgeText(attack: p.attackPoints, defense: p.defensePoints))
                .font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted)
            // One player per line, shrinking a long name rather than spilling into the next square on a phone.
            ForEach(players) { f in
                HStack(spacing: 4) {
                    Dot(color: Theme.color(f), size: 8)
                    Text(scenario.label(scenario.factions.firstIndex(of: f) ?? 0)).font(.caption).foregroundStyle(Theme.text)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, minHeight: 64, maxHeight: .infinity, alignment: .topLeading)
        .background(Disposition.enemies.color.opacity(0.14 * Double(p.attackPoints)), in: RoundedRectangle(cornerRadius: 8))
        .background(Disposition.partners.color.opacity(0.16 * Double(p.defensePoints)), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.rule, lineWidth: 1))
    }

    /// "Attack +2", "Attack +1 · Defense +1", "No edge".
    static func edgeText(attack: Int, defense: Int) -> String {
        let parts = (attack > 0 ? ["Attack +\(attack)"] : []) + (defense > 0 ? ["Defense +\(defense)"] : [])
        return parts.isEmpty ? "No edge" : parts.joined(separator: " · ")
    }
}

/// A row whose first view is `label` wide and whose other views share the rest equally, all as tall as the tallest.
/// (A Grid sizes each column to its content on one line, which overflows a phone.)
struct EqualColumns: Layout {
    var label: CGFloat
    var spacing: CGFloat = 6

    private func widths(_ total: CGFloat, _ n: Int) -> [CGFloat] {
        guard n > 1 else { return [total] }
        let cell = max(0, (total - label - spacing * CGFloat(n - 1)) / CGFloat(n - 1))
        return [label] + Array(repeating: cell, count: n - 1)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 600
        let h = zip(subviews, widths(w, subviews.count)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (v, w) in zip(subviews, widths(bounds.width, subviews.count)) {
            v.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + spacing
        }
    }
}
