import EventKit
import LoggerCore
import SwiftUI
import WidgetKit

/// Quick log in the app: log something with a time, length and note, fix or
/// remove entries, and choose the widget's tiles.
struct LogView: View {
    /// What the sheet is editing: a new entry for a tile, or an existing one.
    private struct Draft: Identifiable {
        let tile: Tile
        let entry: LogEntry?
        var id: String { entry?.id ?? tile.id }
    }

    @Binding var editEntryID: String?
    @Environment(\.scenePhase) private var phase
    @State private var tiles = QuickLogStore.tiles()
    @State private var entries: [LogEntry] = []
    @State private var calendars: [EKCalendar] = []
    @State private var calendarID = Shared.quickLogCalendarID
    @State private var draft: Draft?
    @State private var adding = false
    @State private var newName = ""
    @State private var newEmoji = ""

    var body: some View {
        let today = entries.filter { Calendar.current.isDateInToday(Date(ms: $0.startMs)) }
        let earlier = entries.filter { !Calendar.current.isDateInToday(Date(ms: $0.startMs)) }.prefix(40)
        List {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
                    ForEach(tiles.filter(\.on)) { t in
                        Button { draft = Draft(tile: t, entry: nil) } label: {
                            VStack(spacing: 4) {
                                TileIcon(tileID: t.id, emoji: t.emoji, size: 34)
                                Text(t.label).font(.footnote).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: { Text("Log something") }

            Section("Today") {
                if today.isEmpty { Text("Nothing logged yet today.").foregroundStyle(.secondary) }
                ForEach(today) { row($0, showDay: false) }
            }
            if !earlier.isEmpty {
                Section("Earlier") { ForEach(Array(earlier)) { row($0, showDay: true) } }
            }

            Section {
                ForEach($tiles) { $t in
                    Toggle(isOn: $t.on) { Label { Text(t.label) } icon: { TileIcon(tileID: t.id, emoji: t.emoji) } }
                        .deleteDisabled(!t.custom)
                }
                .onDelete { tiles.remove(atOffsets: $0) }
                .onMove { tiles.move(fromOffsets: $0, toOffset: $1) }
                Button("Add a tile") { adding = true }
            } header: {
                HStack {
                    Text("Tiles")
                    Spacer()
                    EditButton().font(.footnote).textCase(nil)
                }
            } footer: {
                Text("The first \(QuickLog.maxTiles) switched-on tiles show on the Quick log widget. Tap Edit to reorder them.")
            }

            Section {
                Picker("Calendar", selection: $calendarID) {
                    Text("Same as Setup").tag(String?.none)
                    ForEach(calendars, id: \.calendarIdentifier) { c in
                        Text("\(c.title) (\(c.source.title))").tag(Optional(c.calendarIdentifier))
                    }
                }
            }
        }
        .navigationTitle("Log")
        .onAppear(perform: reload)
        .onChange(of: phase) { _, p in if p == .active { reload() } } // the widget may have logged something
        .onChange(of: editEntryID, initial: true) { _, id in
            guard let id else { return }
            reload()
            if let e = entries.first(where: { $0.id == id }) { edit(e) }
            editEntryID = nil
        }
        .onChange(of: tiles) { _, new in
            QuickLogStore.save(tiles: new)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.quickLog)
        }
        .onChange(of: calendarID) { _, id in
            Shared.quickLogCalendarID = id
            Task { await QuickLogger.shared.sync() }
        }
        .sheet(item: $draft) { d in
            EntrySheet(tile: d.tile, entry: d.entry) { new in
                change { await QuickLogger.shared.save(new, was: d.entry) }
            } onDelete: { id in
                change { await QuickLogger.shared.delete(id) }
            }
        }
        .alert("Add a tile", isPresented: $adding) {
            TextField("Name, e.g. Shower", text: $newName)
            TextField("Emoji (optional)", text: $newEmoji)
            Button("Add", action: addTile)
            Button("Cancel", role: .cancel) {}
        }
    }

    private func row(_ e: LogEntry, showDay: Bool) -> some View {
        Button { edit(e) } label: {
            HStack(spacing: 12) {
                TileIcon(tileID: e.tileID, emoji: e.emoji, size: 30)
                VStack(alignment: .leading) {
                    Text(e.label)
                    if !e.note.isEmpty { Text(e.note).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                Text("\(when(e, showDay: showDay)) · \(e.minutes) min").font(.footnote).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions {
            Button("Delete", role: .destructive) { change { await QuickLogger.shared.delete(e.id) } }
        }
    }

    private func when(_ e: LogEntry, showDay: Bool) -> String {
        let date = Date(ms: e.startMs)
        return showDay
            ? date.formatted(.dateTime.weekday().month().day().hour().minute())
            : date.formatted(date: .omitted, time: .shortened)
    }

    private func edit(_ e: LogEntry) {
        draft = Draft(tile: Tile(e.tileID, e.label, e.emoji), entry: e)
    }

    private func reload() {
        tiles = QuickLogStore.tiles()
        entries = QuickLogStore.entries()
        if CalendarStore.shared.authorized { calendars = CalendarStore.shared.writableCalendars() }
    }

    /// Makes a change, then shows it here and on the widget.
    private func change(_ work: @escaping () async -> Void) {
        Task {
            await work()
            entries = QuickLogStore.entries()
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.quickLog)
        }
    }

    private func addTile() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        let emoji = newEmoji.trimmingCharacters(in: .whitespaces).prefix(1)
        if !name.isEmpty {
            tiles.append(Tile("custom-" + UUID().uuidString, name, emoji.isEmpty ? "⭐" : String(emoji), custom: true))
        }
        newName = ""
        newEmoji = ""
    }
}

/// When, how long and a note, for a new entry or an existing one.
private struct EntrySheet: View {
    let tile: Tile
    let entry: LogEntry?
    let onSave: (LogEntry) -> Void
    let onDelete: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var minutes: Int
    @State private var note: String

    init(tile: Tile, entry: LogEntry?, onSave: @escaping (LogEntry) -> Void, onDelete: @escaping (String) -> Void) {
        self.tile = tile
        self.entry = entry
        self.onSave = onSave
        self.onDelete = onDelete
        _start = State(initialValue: entry.map { Date(ms: $0.startMs) } ?? Date())
        _minutes = State(initialValue: entry?.minutes ?? QuickLog.defaultMinutes)
        _note = State(initialValue: entry?.note ?? "")
    }

    private var lengths: [Int] { Set([5, 15, 30, 60, minutes]).sorted() }

    var body: some View {
        NavigationStack {
            Form {
                Section("When") {
                    DatePicker("Started", selection: $start, in: ...Date().addingTimeInterval(60))
                    HStack {
                        ForEach([0, 15, 30, 60], id: \.self) { ago in
                            Button(ago == 0 ? "Now" : ago < 60 ? "\(ago) min ago" : "1 h ago") {
                                start = Date().addingTimeInterval(TimeInterval(-ago * 60))
                            }
                            .font(.footnote)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderless)
                }
                Section("How long") {
                    Picker("How long", selection: $minutes) {
                        ForEach(lengths, id: \.self) { Text($0 == 60 ? "1 h" : "\($0) min").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section {
                    TextField("Note (optional)", text: $note, axis: .vertical)
                } footer: {
                    let health = QuickLogHealth.label(for: tile.id).map { "\nIn Apple Health: \($0)" } ?? ""
                    Text("In your calendar: \(Format.markerTitle(tile.label, at: start.ms, .current))" + health)
                }
                if let entry {
                    Button("Delete", role: .destructive) {
                        onDelete(entry.id)
                        dismiss()
                    }
                }
            }
            .navigationTitle(tile.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(entry == nil ? "Log it" : "Save", action: save) }
            }
        }
    }

    private func save() {
        var e = entry ?? QuickLog.entry(tile, now: Date().ms)
        e.startMs = start.ms
        e.minutes = minutes
        e.note = note
        onSave(e)
        dismiss()
    }
}
