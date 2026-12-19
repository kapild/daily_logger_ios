import SwiftUI
import WidgetKit

/// A tile's icon: an Apple symbol on a coloured circle, or the emoji you chose
/// for a tile you added.
struct TileIcon: View {
    let tileID: String
    let emoji: String
    var size: CGFloat = 26
    /// Grey, for a tile that was just logged.
    var dimmed = false
    @Environment(\.widgetRenderingMode) private var mode

    static let looks: [String: (symbol: String, color: Color)] = [
        "coffee": ("cup.and.saucer.fill", .brown),
        "meal": ("fork.knife", .orange),
        "snack": ("popcorn.fill", .yellow),
        "water": ("drop.fill", .cyan),
        "alcohol": ("wineglass.fill", .purple),
        "meds": ("pills.fill", .red),
        "intimate": ("heart.fill", .pink),
        "nap": ("moon.zzz.fill", .indigo),
        "mood": ("face.smiling", .green),
        "edit": ("pencil", .gray),
    ]

    var body: some View {
        if let look = Self.looks[tileID] {
            Image(systemName: look.symbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                // With clear or tinted icons iOS drops colour, so a solid circle would hide the symbol.
                .background(mode == .fullColor ? (dimmed ? Color.gray : look.color) : Color.white.opacity(0.2), in: Circle())
        } else {
            Text(emoji).font(.system(size: size * 0.8)).frame(width: size, height: size).opacity(dimmed ? 0.5 : 1)
        }
    }
}
