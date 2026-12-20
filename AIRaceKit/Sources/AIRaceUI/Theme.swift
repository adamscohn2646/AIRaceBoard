import SwiftUI
import AIRaceCore

/// The dark palette of the published board images.
enum Theme {
    /// Screen background behind the cards; a shade darker than a card so cards stand out.
    static let page = Color(hex: "#0C1015")
    /// Card background (the published images' background).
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
    /// "#RGB", "#RRGGBB" or "#RRGGBBAA"; anything else is the neutral grey.
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        var alpha = 1.0
        if h.count == 8, let a = UInt64(h.suffix(2), radix: 16) { alpha = Double(a) / 255; h = String(h.prefix(6)) }
        let v = h.count == 6 ? UInt64(h, radix: 16) ?? 0x9AA3AE : 0x9AA3AE
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: alpha)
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
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.rule, lineWidth: 1))
    }
}

struct Dot: View {
    let color: Color
    var size: CGFloat = 10
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}
