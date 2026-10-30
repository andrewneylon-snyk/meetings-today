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
                Text("Loading your meetings…").padding(.horizontal, 10).padding(.vertical, 4)
            }

            ForEach(store.timedToday) { m in MeetingRow(meeting: m) }

            if store.lastUpdated != nil {
                Divider().padding(.vertical, 4)
                Text("Tomorrow · \(headerFormat.string(from: store.tomorrowDate))")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 10).padding(.bottom, 2)
                if store.tomorrowFirstThree.isEmpty {
                    Text("Nothing scheduled").font(.callout)
                        .padding(.horizontal, 10).padding(.vertical, 2)
                }
                ForEach(store.tomorrowFirstThree) { m in
                    if m.allDay { AllDayRow(meeting: m) } else { MeetingRow(meeting: m) }
                }
            }

            Divider().padding(.vertical, 4)

            ActionRow(title: store.status == .loading ? "Refreshing…" : "Refresh") { store.refresh() }
            ActionRow(title: "Quit") { NSApplication.shared.terminate(nil) }
        }
        .foregroundStyle(Color.secondary)
        .padding(.vertical, 8)
        .frame(width: 360)
    }
}

struct AllDayRow: View {
    let meeting: Meeting
    var body: some View {
        RowButton(action: { dismissPopover(); MeetingStore.shared.open(meeting) }) {
            HStack(spacing: 8) {
                Text("All day").frame(width: 84, alignment: .leading)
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
        // Ended meetings are a darker grey; the dot always matches the text.
        let tone = store.hasEnded(meeting) ? Color(nsColor: .tertiaryLabelColor) : Color.secondary
        RowButton(action: { dismissPopover(); MeetingStore.shared.open(meeting) }) {
            HStack(spacing: 8) {
                Circle().frame(width: 8, height: 8)
                Text(timeFormat.string(from: meeting.start)).monospacedDigit().lineLimit(1).frame(width: 68, alignment: .leading)
                Text(meeting.title).lineLimit(1)
                Spacer(minLength: 4)
                Hint(text: meeting.kind.hint)
            }
            .foregroundStyle(tone)
        }
    }
}

struct Hint: View {
    let text: String
    var body: some View {
        Text(text).font(.caption2)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(Color.gray.opacity(0.15)))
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
