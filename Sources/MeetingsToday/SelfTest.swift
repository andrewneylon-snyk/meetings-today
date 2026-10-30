import AppKit
import SwiftUI
import UserNotifications

/// `MeetingsToday --selftest [--snapshot file.png]` prints what the app would show and can draw the
/// dropdown to a picture, without opening any window or link. MT_SIMULATE=empty|error|offline fakes states.
enum SelfTest {
    static func run() {
        Task { @MainActor in
            if CommandLine.arguments.contains("--notify-test") {
                // Fires a real test reminder in 5 seconds.
                Notifier.shared.setup()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let s = await UNUserNotificationCenter.current().notificationSettings()
                print("Notification permission: \(s.authorizationStatus.rawValue) (2 = allowed)")
                let t = Meeting(id: "test", title: "Test meeting", start: Date().addingTimeInterval(125), end: Date().addingTimeInterval(1800),
                                allDay: false, videoLink: URL(string: "https://meet.google.com/"), eventLink: nil, attendeeEmails: [], description: "", isExternal: false)
                Notifier.shared.schedule([t])
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
                print("Scheduled reminders: \(pending.count)")
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                let shown = await UNUserNotificationCenter.current().deliveredNotifications()
                print("Delivered: \(shown.count)")
                exit(0)
            }
            if CommandLine.arguments.contains("--login-test") {
                LoginItem.shared.set(true)
                print("After ON: enabled=\(LoginItem.shared.enabled) note=\(LoginItem.shared.note ?? "none")")
                LoginItem.shared.set(false)
                print("After OFF: enabled=\(LoginItem.shared.enabled)")
                exit(0)
            }
            let store = MeetingStore.shared
            store.refresh()
            while store.status == .idle || store.status == .loading { try? await Task.sleep(nanoseconds: 300_000_000) }

            let f = DateFormatter(); f.dateFormat = "h:mm a"
            print("Tomorrow: \(store.tomorrowFirstThree.map(\.title))")
            print("Shortcut registration code (0 = OK): \(HotKey.register(keyCode: 38, modifiers: 0x900) {})")
            print("Join-next would open: \(store.nextMeeting.flatMap { MeetingStore.destination(for: $0)?.absoluteString.prefix(60) } ?? "nothing")")
            print("Start at login currently: \(LoginItem.shared.enabled)")
            print("Status: \(store.status)")
            print("Menu bar text: \(store.barTitle ?? "(icon only)")")
            for m in store.meetings {
                let when = m.allDay ? "All day " : f.string(from: m.start)
                let dest = MeetingStore.destination(for: m)?.absoluteString.prefix(70) ?? "-"
                print("\(when)\t[\(m.kind.hint)]\t\(m.isExternal ? "customer" : "internal")\t\(store.hasEnded(m) ? "ended" : "upcoming")\t\(m.title)\t→ \(dest)")
            }
            if CommandLine.arguments.contains("--prep"), let m = store.nextMeeting {
                store.prepMe(m)
                while store.prep[m.id] == .loading || store.prep[m.id] == nil { try? await Task.sleep(nanoseconds: 300_000_000) }
                print("Prep for \(m.title):\n\(store.prep[m.id]!)")
            }
            if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
                let view = MenuView(store: store).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark)
                let r = ImageRenderer(content: view)
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
                    print("Snapshot saved")
                }
            }
            exit(0)
        }
    }
}
