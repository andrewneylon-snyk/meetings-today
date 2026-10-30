import AppKit
import SwiftUI

private let timeFormat: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "h:mm a"; return f
}()
private let headerFormat: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "EEE MMM d"; return f
}()

struct MenuView: View {
    @ObservedObject var store: MeetingStore
    @ObservedObject private var login = LoginItem.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Today · \(headerFormat.string(from: store.now))")
                .font(.headline)
                .padding(.horizontal, 10).padding(.bottom, 4)

            if case .error(let message) = store.status {
                Text(message)
                    .font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 4)
            }

            ForEach(store.allDayToday) { m in AllDayRow(meeting: m) }

            if store.timedToday.isEmpty && store.allDayToday.isEmpty && store.status == .loading && store.lastUpdated == nil {
                Text("Loading your meetings…").foregroundStyle(.secondary).padding(.horizontal, 10).padding(.vertical, 4)
            }

            ForEach(store.timedToday) { m in MeetingRow(meeting: m) }

            if store.nextMeeting == nil && store.lastUpdated != nil {
                Text("No more meetings today 🎉")
                    .padding(.horizontal, 10).padding(.vertical, 6)
            }

            if store.lastUpdated != nil {
                Divider().padding(.vertical, 4)
                Text("Tomorrow · \(headerFormat.string(from: store.tomorrowDate))")
                    .font(.subheadline.bold()).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.bottom, 2)
                if store.tomorrowFirstThree.isEmpty {
                    Text("Nothing scheduled").font(.callout).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 2)
                }
                ForEach(store.tomorrowFirstThree) { m in
                    if m.allDay { AllDayRow(meeting: m) } else { MeetingRow(meeting: m) }
                }
            }

            Divider().padding(.vertical, 4)

            ActionRow(title: store.status == .loading ? "Refreshing…" : "Refresh") { store.refresh() }
            Text("Last updated: \(store.lastUpdated.map { timeFormat.string(from: $0) } ?? "never")")
                .font(.caption2).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.vertical, 2)
            Toggle("Start at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                .toggleStyle(.checkbox).padding(.horizontal, 14).padding(.vertical, 2)
            if let note = login.note {
                Text(note).font(.caption2).foregroundStyle(.orange).padding(.horizontal, 14)
            }
            Text("Join current/next meeting: ⌥⌘J").font(.caption2).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.vertical, 2)
            ActionRow(title: "Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding(.vertical, 8)
        .frame(width: 360)
    }
}

struct AllDayRow: View {
    let meeting: Meeting
    var body: some View {
        RowButton(action: { dismissPopover(); MeetingStore.shared.open(meeting) }) {
            HStack(spacing: 8) {
                Text("All day").foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
                Text(meeting.title).lineLimit(1)
                Spacer(minLength: 4)
                Hint(text: "Event")
            }
        }
    }
}

struct MeetingRow: View {
    let meeting: Meeting
    @ObservedObject private var store = MeetingStore.shared
    var body: some View {
        let ended = store.hasEnded(meeting)
        VStack(alignment: .leading, spacing: 0) {
            mainRow(ended: ended)
            PrepLine(meeting: meeting, state: store.prep[meeting.id]).opacity(ended ? 0.4 : 1)
        }
    }

    private func mainRow(ended: Bool) -> some View {
        RowButton(action: { dismissPopover(); MeetingStore.shared.open(meeting) }) {
            HStack(spacing: 8) {
                Circle().fill(meeting.isExternal ? Color.purple : Color.gray).frame(width: 8, height: 8)
                Text(timeFormat.string(from: meeting.start)).monospacedDigit().lineLimit(1).frame(width: 68, alignment: .leading)
                Text(meeting.title).lineLimit(1)
                    .foregroundStyle(meeting.isExternal ? Color.purple : Color.primary)
                Spacer(minLength: 4)
                Hint(text: meeting.kind.hint)
            }
            .opacity(ended ? 0.4 : 1)
        }
    }
}

struct Hint: View {
    let text: String
    var body: some View {
        Text(text).font(.caption2).foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(Color.secondary.opacity(0.15)))
    }
}

struct ActionRow: View {
    let title: String
    let action: () -> Void
    var body: some View {
        RowButton(action: action) { Text(title); Spacer() }
    }
}

/// A full-width clickable row with a hover highlight, like a normal menu item.
struct RowButton<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            content()
                .padding(.horizontal, 10).padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5).fill(hover.isOver ? Color.accentColor.opacity(0.25) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .onHover { hover.isOver = $0 }
    }
}

/// Closes the dropdown after a click.
func dismissPopover() {
    NSApp.keyWindow?.orderOut(nil)
}

/// Remembers whether the mouse is over a row.
final class HoverState: ObservableObject {
    @Published var isOver = false
}


/// The "Prep me" link under a meeting, and Claude's 3-bullet answer once it arrives.
struct PrepLine: View {
    let meeting: Meeting
    let state: MeetingStore.PrepState?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch state {
            case .none, .failed:
                if case .failed(let msg)? = state { Text(msg).font(.caption2).foregroundStyle(.orange) }
                Button("✨ Prep me") { MeetingStore.shared.prepMe(meeting) }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(Color.accentColor)
            case .loading?:
                Text("Preparing…").font(.caption).foregroundStyle(.secondary)
            case .done(let text)?:
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 106).padding(.trailing, 14).padding(.bottom, 4)
    }
}
