import LoggerCore
import SwiftUI
import WidgetKit

struct NextUpMoment: TimelineEntry {
    let date: Date
    /// Nil until calendar access is allowed.
    let board: Board?

    static func sample(_ now: Date = Date()) -> NextUpMoment {
        let at = { (min: Double) in now.addingTimeInterval(min * 60).ms }
        let events = [
            FeedEvent(title: "Stand-up", begin: at(-102), end: at(-72), color: 0xFF9500),
            FeedEvent(title: "Design review", begin: at(-41), end: at(-11), color: 0x007AFF),
            FeedEvent(title: "Focus block", begin: at(-11), end: at(19), color: 0x007AFF),
            FeedEvent(title: "Shuttle", begin: at(31), end: at(71), color: 0x34C759),
            FeedEvent(title: "Dinner", begin: at(110), end: at(170), color: 0xAF52DE),
        ]
        return NextUpMoment(date: now, board: NextUpProvider.board(events, now.ms))
    }
}

struct NextUpProvider: TimelineProvider {
    static func board(_ events: [FeedEvent], _ now: Int64) -> Board {
        NextUpBoard.build(events, now: now, calendar: .current, nextCount: 3)
    }

    func placeholder(in context: Context) -> NextUpMoment { .sample() }

    func getSnapshot(in context: Context, completion: @escaping (NextUpMoment) -> Void) {
        let now = Date()
        if context.isPreview { return completion(.sample(now)) }
        completion(NextUpMoment(date: now, board: NextUpSource.events(now: now).map { Self.board($0, now.ms) }))
    }

    /// Two hours drawn ahead, a picture a minute, so the countdowns keep moving
    /// without waking anything. New events are picked up about every half hour,
    /// and whenever the app runs.
    func getTimeline(in context: Context, completion: @escaping (WidgetKit.Timeline<NextUpMoment>) -> Void) {
        let now = Date()
        guard let events = NextUpSource.events(now: now) else {
            return completion(WidgetKit.Timeline(entries: [NextUpMoment(date: now, board: nil)], policy: .after(now.addingTimeInterval(3600))))
        }
        let moments = NextUpBoard.ticks(from: now.ms, count: 120).map { NextUpMoment(date: Date(ms: $0), board: Self.board(events, $0)) }
        completion(WidgetKit.Timeline(entries: moments, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct NextUpWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.nextUp, provider: NextUpProvider()) { moment in
            NextUpWidgetView(moment: moment)
        }
        .configurationDisplayName("Next Up")
        .description("What just ended, and a countdown to what's next.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct NextUpWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let moment: NextUpMoment

    var body: some View {
        NextUpPanel(moment: moment, large: family == .systemLarge).containerBackground(Palette.card, for: .widget)
    }
}

/// Large: the last two events, a "now" line and the next three. Medium: the next two.
struct NextUpPanel: View {
    let moment: NextUpMoment
    let large: Bool

    var body: some View {
        VStack(spacing: 8) {
            if let board = moment.board {
                if large {
                    if !board.done.isEmpty {
                        HStack(spacing: 8) { ForEach(board.done.indices, id: \.self) { PastTile(tile: board.done[$0]) } }
                    }
                    nowLine
                }
                let next = Array(board.next.prefix(large ? 3 : 2))
                if next.isEmpty {
                    message("Nothing coming up this week.")
                } else {
                    VStack(spacing: 7) { ForEach(next.indices, id: \.self) { UpcomingTile(tile: next[$0], large: large) } }
                }
            } else {
                message("Open Daily Logger and allow calendar access.")
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var nowLine: some View {
        HStack(spacing: 0) {
            line
            Text(verbatim: "Now \(Format.clock(moment.date.ms, .current).split(separator: " ")[0])")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .background(SolidFill(color: .red, radius: 10))
            line
        }
    }

    private var line: some View { Rectangle().fill(.red).frame(height: 2) }

    private func message(_ s: String) -> some View {
        Text(s).font(.system(size: 13)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PastTile: View {
    let tile: BoardTile

    var body: some View {
        Link(destination: AppLink.event(at: tile.event.begin)) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(tile.event.title).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 0)
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                }
                Text(tile.relative).font(.system(size: 11))
                Meter(percent: tile.bar, color: .gray).padding(.top, 5)
            }
            .foregroundStyle(Color.secondary) // a plain .secondary turns blue inside a Link
            .lineLimit(1)
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Palette.tile, in: .rect(cornerRadius: 14, style: .continuous))
        }
    }
}

/// An event in its calendar's colour: solid while it's on, pale with a stripe before that.
private struct UpcomingTile: View {
    let tile: BoardTile
    let large: Bool

    private var running: Bool { tile.state == .now }
    private var hex: UInt32 { tile.event.color ?? 0x007AFF }

    var body: some View {
        let color = Color(hex: hex)
        let ink = running ? Color.text(on: hex) : Color.primary
        Link(destination: AppLink.event(at: tile.event.begin)) {
            HStack(spacing: 9) {
                if !running { Capsule().fill(color).frame(width: 4).padding(.vertical, 8) }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(tile.event.title).font(.system(size: 15, weight: .semibold))
                        Spacer(minLength: 0)
                        Text(tile.relative).font(.system(size: 13, weight: .semibold)).layoutPriority(1)
                    }
                    Text(tile.times).font(.system(size: 11)).opacity(running ? 0.85 : 0.6)
                    Meter(percent: tile.bar, color: running ? ink : color).padding(.top, 5)
                }
            }
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.leading, running ? 12 : 9)
            .padding(.trailing, 12)
            // A lone event keeps a normal height instead of filling the widget.
            .frame(maxWidth: .infinity, maxHeight: large ? 84 : .infinity)
            .background {
                if running {
                    SolidFill(color: color, radius: 14)
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(color.opacity(0.18))
                }
            }
        }
    }
}
