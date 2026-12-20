import SwiftUI
import AIRaceCore

/// The dark palette of the published board images.
enum Theme {
    static let background = Color(hex: "#12171E")
    static let panel = Color(hex: "#1A2029")
    static let hull = Color(hex: "#232B36")
    static let rule = Color(hex: "#2B333E")
    static let line = Color(hex: "#5B6573")
    static let text = Color(hex: "#ECEFF3")
    static let muted = Color(hex: "#9AA3AE")
    static let accent = Color(hex: "#F2C94C")

    static func color(_ f: Faction?) -> Color { Color(hex: f?.color ?? "#9AA3AE") }
}

extension Color {
    init(hex: String) {
        let v = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), radix: 16) ?? 0x9AA3AE
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// "#RRGGBB" for storing a picked colour in a scenario.
    var hex: String {
        let r = resolve(in: EnvironmentValues())
        func c(_ x: Float) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r.red), c(r.green), c(r.blue))
    }
}

/// Small caps heading used across cards ("STATE OF PLAY", "PLAYER").
struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(Theme.muted)
    }
}

/// The dark rounded card every screen sits on.
struct Tile<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct Dot: View {
    let color: Color
    var size: CGFloat = 10
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}
