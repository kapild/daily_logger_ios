import SwiftUI
import WidgetKit

/// Apple's system colours, so the widgets switch with light and dark mode.
enum Palette {
    static let card = Color(.secondarySystemGroupedBackground)
    static let tile = Color(.tertiarySystemFill)
    static let done = Color(.secondarySystemFill)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Black or white, whichever reads better on `hex`.
    static func text(on hex: UInt32) -> Color {
        let part = { (shift: UInt32) in Double(hex >> shift & 0xFF) / 255 }
        return 0.299 * part(16) + 0.587 * part(8) + 0.114 * part(0) > 0.65 ? .black : .white
    }
}

/// A rounded rectangle in a solid colour. With clear or tinted Home Screen
/// icons iOS keeps only transparency and drops colour, so a solid shape would
/// hide the text on it; there it becomes a faint one.
struct SolidFill: View {
    @Environment(\.widgetRenderingMode) private var mode
    let color: Color
    let radius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(mode == .fullColor ? color : .white.opacity(0.3))
    }
}

/// A thin bar, `percent` full.
struct Meter: View {
    let percent: Int
    let color: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.25))
                Capsule().fill(color).frame(width: max(5, g.size.width * CGFloat(percent) / 100))
            }
        }
        .frame(height: 5)
    }
}
