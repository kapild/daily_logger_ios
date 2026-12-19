import SwiftUI

struct ContentView: View {
    private enum Page { case setup, found, log, activity }

    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var page = Page.setup
    /// The entry to edit, when opened from the widget's Edit button.
    @State private var editEntryID: String?

    var body: some View {
        TabView(selection: $page) {
            NavigationStack { SetupView() }
                .tabItem { Label("Setup", systemImage: "gearshape") }
                .tag(Page.setup)
            NavigationStack { SignalsView() }
                .tabItem { Label("Found", systemImage: "dot.radiowaves.left.and.right") }
                .tag(Page.found)
            NavigationStack { LogView(editEntryID: $editEntryID) }
                .tabItem { Label("Log", systemImage: "plus.circle") }
                .tag(Page.log)
            NavigationStack { ActivityView() }
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }
                .tag(Page.activity)
        }
        .onChange(of: phase) { _, p in
            if p == .active {
                Task { await SyncCoordinator.shared.syncAll(reason: "App opened") }
            }
        }
        .onOpenURL(perform: follow)
    }

    /// A tap on a widget.
    private func follow(_ url: URL) {
        switch url.host {
        case "log":
            page = .log
            editEntryID = AppLink.value("entry", in: url)
        case "event":
            // Widgets can only open their own app, so pass the tap on to Calendar.
            guard let ms = AppLink.value("at", in: url).flatMap(Int64.init),
                  let calendar = URL(string: "calshow:\(Int(Date(ms: ms).timeIntervalSinceReferenceDate))") else { return }
            openURL(calendar)
        default:
            break
        }
    }
}
