import AppKit
import SwiftUI

private let timeFormat: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "h:mm a"; return f
}()
private let headerFormat: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "EEE MMM d"; return f
}()

private let logoImage: NSImage? = Bundle.main.url(forResource: "logo-snyk-white", withExtension: "png").flatMap { NSImage(contentsOf: $0) }

/// Shared greys: everything in the menu is white at different strengths.
enum Tone {
    static let normal = Color.white.opacity(0.72)
    static let ended = Color.white.opacity(0.3)
    static let hover = Color.white.opacity(0.12)
}

struct MenuView: View {
    @ObservedObject var store: MeetingStore
    /// The see-through dark glass. Turned off only for the offscreen test picture.
    var glass = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Today · \(headerFormat.string(from: store.now))")
                    .font(.headline)
                Spacer()
                if let logo = logoImage {
                    Image(nsImage: logo).resizable().scaledToFit().frame(height: 26)
                }
            }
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
                if store.tomorrowMeetings.isEmpty {
                    Text("Nothing scheduled").font(.callout)
                        .padding(.horizontal, 10).padding(.vertical, 2)
                }
                ForEach(store.tomorrowMeetings) { m in
                    if m.allDay { AllDayRow(meeting: m) } else { MeetingRow(meeting: m) }
                }
            }

            Divider().padding(.vertical, 4)

            ActionRow(title: store.status == .loading ? "Refreshing…" : "Refresh") { store.refresh() }
            ActionRow(title: "Quit") { NSApplication.shared.terminate(nil) }
        }
        .foregroundStyle(Tone.normal)
        .padding(.vertical, 8)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)   // the content decides the window height, so it shrinks with it
        .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 1)   // keeps text readable on bright wallpapers
        .background(glass ? AnyView(ZStack { DarkGlass(); Color(white: 0.1).opacity(0.04) }) : AnyView(Color(white: 0.16)))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .environment(\.colorScheme, .dark)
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
                ServiceLogo(kind: .event)
            }
        }
    }
}

struct MeetingRow: View {
    let meeting: Meeting
    @ObservedObject private var store = MeetingStore.shared

    var body: some View {
        // Ended meetings are a darker grey; the dot always matches the text.
        let tone = store.hasEnded(meeting) ? Tone.ended : Tone.normal
        RowButton(action: { dismissPopover(); MeetingStore.shared.open(meeting) }) {
            HStack(spacing: 8) {
                Circle().frame(width: 8, height: 8)
                Text(timeFormat.string(from: meeting.start)).monospacedDigit().lineLimit(1).frame(width: 68, alignment: .leading)
                Text(meeting.title).lineLimit(1)
                Spacer(minLength: 4)
                ServiceLogo(kind: meeting.kind, dimmed: store.hasEnded(meeting))
            }
            .foregroundStyle(tone)
        }
    }
}

/// The meeting service's logo in full color (dimmed once the meeting has ended).
struct ServiceLogo: View {
    let kind: LinkKind
    var dimmed = false
    var body: some View {
        if let img = Bundle.main.url(forResource: "svc-\(kind.logoName)", withExtension: "png").flatMap({ NSImage(contentsOf: $0) }) {
            Image(nsImage: img).resizable().scaledToFit()
                .frame(width: 20, height: 20)
                .opacity(dimmed ? 0.4 : 1)
                .help(kind.hint)
        } else {
            Text(kind.hint).font(.caption2)   // fallback if the image is missing
        }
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
                .background(RoundedRectangle(cornerRadius: 5).fill(hover.isOver ? Tone.hover : .clear))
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


/// Dark, clear (lightly blurred) see-through background. Also keeps the window dark even when the Mac is in light mode.
struct DarkGlass: NSViewRepresentable {
    final class GlassView: NSVisualEffectView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window else { return }
            w.appearance = NSAppearance(named: .darkAqua)
            w.isOpaque = false
            w.backgroundColor = .clear
        }
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = GlassView()
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .active
        v.alphaValue = 0.55   // lets more of the wallpaper through
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
