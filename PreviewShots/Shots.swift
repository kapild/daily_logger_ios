import LoggerCore
import SwiftUI
import XCTest

final class Shots: XCTestCase {
    func testSymbolsExist() {
        for name in TileIcon.looks.values.map(\.symbol) + ["bed.double.fill", "figure.run", "figure.walk", "flame.fill", "arrow.clockwise", "checkmark", "pencil"] {
            XCTAssertNotNil(UIImage(systemName: name), name)
        }
    }

    @MainActor func testDraw() throws {
        let now = Calendar.current.date(bySettingHour: 16, minute: 41, second: 0, of: Date())!
        var quick = QuickLogMoment.sample(now)
        let log = { (tile: Int, minutes: Double) in QuickLog.entry(QuickLog.defaultTiles[tile], now: now.addingTimeInterval(-minutes * 60).ms) }
        quick = QuickLogMoment(date: now, tiles: quick.tiles, entries: [log(0, 300), log(1, 200), log(3, 90), log(3, 60), log(5, 400)])
        let tapped = QuickLogMoment(date: now, tiles: quick.tiles + [], entries: quick.entries + [log(0, 0.05)])
        let next = NextUpMoment.sample(now), health = HealthMoment.sample(now)
        func column(_ scheme: ColorScheme) -> some View {
            VStack(spacing: 14) {
                box(QuickLogBoard(moment: tapped, large: true), 354)
                box(NextUpPanel(moment: next, large: true), 354)
                box(HealthPanel(moment: health, large: true), 354)
                box(QuickLogBoard(moment: quick, large: false), 158)
                box(QuickLogBoard(moment: tapped, large: false), 158)
                box(NextUpPanel(moment: next, large: false), 158)
                box(HealthPanel(moment: health, large: false), 158)
            }
            .padding(14)
            .background(scheme == .dark ? Color(white: 0.02) : Color(white: 0.85))
            .environment(\.colorScheme, scheme)
        }
        let r = ImageRenderer(content: HStack(spacing: 0) { column(.light); column(.dark) })
        r.scale = 2
        try XCTUnwrap(r.uiImage?.jpegData(compressionQuality: 0.85)).write(to: URL(fileURLWithPath: "/tmp/shots.jpg"))
    }

    @MainActor private func box(_ v: some View, _ h: CGFloat) -> some View {
        v.frame(width: 338, height: h).background(Palette.card).clipShape(.rect(cornerRadius: 24))
    }
}
