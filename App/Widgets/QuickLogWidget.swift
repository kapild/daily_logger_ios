import AppIntents
import LoggerCore
import SwiftUI
import WidgetKit

struct QuickLogMoment: TimelineEntry {
    let date: Date
    let tiles: [Tile]
    /// The last day or so, enough for today's counts and recent taps.
    let entries: [LogEntry]

    static func sample(_ date: Date = Date()) -> QuickLogMoment {
        QuickLogMoment(date: date, tiles: QuickLog.defaultTiles, entries: [])
    }
}

struct QuickLogProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickLogMoment { .sample() }

    func getSnapshot(in context: Context, completion: @escaping (QuickLogMoment) -> Void) {
        completion(context.isPreview ? .sample() : current(Date()))
    }

    /// Now, then each moment it changes by itself: the "logged" line goes after
    /// 15 seconds, the tile unlocks after 2 minutes, counts reset at midnight.
    func getTimeline(in context: Context, completion: @escaping (WidgetKit.Timeline<QuickLogMoment>) -> Void) {
        let now = current(Date())
        let later = QuickLog.redraws(now.entries, after: now.date.ms, calendar: .current)
            .map { QuickLogMoment(date: Date(ms: $0), tiles: now.tiles, entries: now.entries) }
        completion(WidgetKit.Timeline(entries: [now] + later, policy: .atEnd))
    }

    private func current(_ now: Date) -> QuickLogMoment {
        let recent = now.addingTimeInterval(-86_400).ms
        return QuickLogMoment(
            date: now,
            tiles: Array(QuickLogStore.tiles().filter(\.on).prefix(QuickLog.maxTiles)),
            entries: QuickLogStore.entries(now: now).filter { max($0.startMs, $0.tappedMs) >= recent })
    }
}

struct QuickLogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.quickLog, provider: QuickLogProvider()) { moment in
            QuickLogWidgetView(moment: moment)
        }
        .configurationDisplayName("Quick log")
        .description("Tap a tile to add it to your calendar.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct QuickLogWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let moment: QuickLogMoment

    var body: some View {
        QuickLogBoard(moment: moment, large: family == .systemLarge)
            .containerBackground(Palette.card, for: .widget)
            .widgetURL(AppLink.log)
    }
}

/// Large: the Android layout, a 3 by 3 grid under a title. Medium: two rows of
/// five, with the edit button as the last tile.
struct QuickLogBoard: View {
    let moment: QuickLogMoment
    let large: Bool

    private var now: Int64 { moment.date.ms }
    private var columns: Int { large ? 3 : 5 }
    /// Tiles in order, then nil for the medium size's edit button.
    private var cells: [Tile?] {
        let tiles = moment.tiles.map(Optional.some)
        return large ? tiles : tiles + [nil]
    }

    var body: some View {
        let counts = QuickLog.counts(moment.entries, on: now, calendar: .current)
        VStack(spacing: 6) {
            if large {
                HStack {
                    Text("Quick log").font(.system(size: 15, weight: .bold))
                    Spacer()
                    Link(destination: AppLink.log) {
                        Image(systemName: "pencil").font(.system(size: 15, weight: .semibold)).foregroundStyle(.blue).padding(.horizontal, 4)
                    }
                }
            }
            ForEach(Array(stride(from: 0, to: cells.count, by: columns)), id: \.self) { start in
                HStack(spacing: 6) {
                    ForEach(start..<start + columns, id: \.self) { i in
                        if i >= cells.count {
                            Color.clear
                        } else if let tile = cells[i] {
                            button(tile, count: counts[tile.id] ?? 0)
                        } else {
                            Link(destination: AppLink.log) { face(Tile("edit", "Edit", ""), "Edit") }
                        }
                    }
                }
            }
            if let entry = QuickLog.toConfirm(moment.entries, now: now) {
                LoggedLine(entry: entry).frame(height: large ? 34 : 30)
            }
        }
        .padding(12)
    }

    private func button(_ t: Tile, count: Int) -> some View {
        let done = QuickLog.coolingDown(moment.entries, tileID: t.id, now: now) != nil
        let label = (done ? "✓ " : "") + t.label + (count > 0 ? " · \(count)" : "")
        return Button(intent: LogTileIntent(t.id)) {
            face(t, label, logged: count > 0, done: done)
        }
        .buttonStyle(.plain)
        .invalidatableContent()
    }

    private func face(_ t: Tile, _ label: String, logged: Bool = false, done: Bool = false) -> some View {
        VStack(spacing: large ? 6 : 3) {
            TileIcon(tileID: t.id, emoji: t.emoji, size: large ? 36 : 26, dimmed: done)
            Text(label)
                .font(.system(size: large ? 12 : 10, weight: logged && !done ? .semibold : .medium))
                .foregroundStyle(logged && !done ? Color.primary : Color.secondary) // a plain .secondary turns blue inside a Link
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(done ? Palette.done : Palette.tile, in: .rect(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// "Coffee logged · 4:41 PM", with Edit and Undo.
private struct LoggedLine: View {
    let entry: LogEntry

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                TileIcon(tileID: entry.tileID, emoji: entry.emoji, size: 20)
                Text("\(entry.label) logged · \(Format.clock(entry.startMs, .current))")
                    .font(.system(size: 13, weight: .semibold))
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            Link(destination: AppLink.edit(entry.id)) { action("Edit") }
            Button(intent: UndoLogIntent(entry.id)) { action("Undo") }.buttonStyle(.plain)
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .background(Palette.tile, in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func action(_ s: String) -> some View {
        Text(s).font(.system(size: 13, weight: .semibold)).foregroundStyle(.blue)
            .frame(maxHeight: .infinity).contentShape(Rectangle())
    }
}
