import SwiftUI

@main
struct MeetingsTodayApp: App {
    @StateObject private var store = MeetingStore.shared

    init() {
        NSApplication.shared.setActivationPolicy(.accessory) // no Dock icon
        if CommandLine.arguments.contains("--selftest") {
            SelfTest.run()
        } else {
            MeetingStore.shared.start()
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView(store: store)
        } label: {
            Image(systemName: "calendar")
            if let title = store.barTitle { Text(title) }
        }
        .menuBarExtraStyle(.window)
    }
}
