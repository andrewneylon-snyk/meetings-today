import AppKit
import Carbon.HIToolbox
import Network
import SwiftUI

@MainActor
final class MeetingStore: ObservableObject {
    static let shared = MeetingStore()

    enum Status: Equatable { case idle, loading, ok, error(String) }

    @Published private(set) var meetings: [Meeting] = []
    @Published private(set) var now = Date()
    @Published private(set) var status: Status = .idle
    @Published private(set) var lastUpdated: Date?

    private let pathMonitor = NWPathMonitor()
    private var online = true
    private var started = false

    /// For testing: MT_SIMULATE=empty | error | offline
    private let simulate = ProcessInfo.processInfo.environment["MT_SIMULATE"]

    func start() {
        guard !started else { return }
        started = true
        Notifier.shared.setup()
        LoginItem.shared.enableAutomatically()
        // Option+Command+J joins the current or next meeting.
        HotKey.register(keyCode: Int(kVK_ANSI_J), modifiers: cmdKey | optionKey) { [weak self] in self?.joinNext() }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.online = path.status == .satisfied }
        }
        pathMonitor.start(queue: DispatchQueue(label: "net"))

        // Refresh every 5 minutes; update the countdown every minute.
        let refreshTimer = Timer(timeInterval: 300, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        let tickTimer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in Task { @MainActor in self?.now = Date() } }
        RunLoop.main.add(refreshTimer, forMode: .common)
        RunLoop.main.add(tickTimer, forMode: .common)
        // Refresh right after the Mac wakes from sleep.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        if status == .loading { return }
        status = .loading
        Task {
            do {
                let result = try await load()
                meetings = result
                lastUpdated = Date()
                now = Date()
                status = .ok
                Notifier.shared.schedule(result)
            } catch let e as CalendarError {
                status = .error(!online ? CalendarError.offline.message : e.message)
            } catch {
                status = .error(CalendarError.badResponse.message)
            }
        }
    }

    private func load() async throws -> [Meeting] {
        switch simulate {
        case "empty": return []
        case "demo": return Self.demoMeetings()
        case "error": throw CalendarError.notSignedIn
        case "expired": throw CalendarError.signInExpired
        case "offline": throw CalendarError.offline
        default:
            if !online { throw CalendarError.offline }
            return try await CalendarService.fetchMeetings()
        }
    }

    private static func demoMeetings() -> [Meeting] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(byAdding: .minute, value: day * 1440 + h * 60 + m, to: today)! }
        func mk(_ t: String, _ d: Int, _ h: Int, _ link: String?, ext: Bool, desc: String = "") -> Meeting {
            Meeting(id: t, title: t, start: at(d, h), end: at(d, h, 30), allDay: false, videoLink: link.flatMap(URL.init(string:)),
                    eventLink: URL(string: "https://calendar.google.com/"), attendeeEmails: [], description: desc, isExternal: ext)
        }
        let soon = Date().addingTimeInterval(12 * 60)
        let next = Meeting(id: "Demo standup", title: "Demo standup", start: soon, end: soon.addingTimeInterval(1800), allDay: false,
                           videoLink: URL(string: "https://meet.google.com/abc-defg-hij"), eventLink: nil, attendeeEmails: [], description: "Agenda: 1) sprint status 2) blockers 3) demo of the new login page. Please bring questions about the release date.", isExternal: false)
        return [mk("Tomorrow kickoff", 1, 9, "https://zoom.us/j/123456789", ext: true), mk("Tomorrow design review", 1, 11, nil, ext: false),
                mk("Tomorrow 1:1", 1, 13, "https://meet.google.com/xyz", ext: false), mk("Tomorrow retro", 1, 16, nil, ext: false), next]
    }

    // MARK: What to show

    private var cal: Calendar { Calendar.current }

    /// All-day events covering today (end date is exclusive).
    var allDayToday: [Meeting] {
        let start = cal.startOfDay(for: now)
        return meetings.filter { $0.allDay && $0.start <= start && $0.end > start }
    }

    var timedToday: [Meeting] {
        meetings.filter { !$0.allDay && cal.isDate($0.start, inSameDayAs: now) }.sorted { $0.start < $1.start }
    }

    var tomorrowDate: Date { cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))! }

    /// Tomorrow's first 3 meetings (all-day events first).
    var tomorrowMeetings: [Meeting] {
        let day = tomorrowDate
        let next = cal.date(byAdding: .day, value: 1, to: day)!
        let all = meetings.filter { $0.allDay && $0.start <= day && $0.end > day }
        let timed = meetings.filter { !$0.allDay && $0.start >= day && $0.start < next }
        return all + timed
    }

    func hasEnded(_ m: Meeting) -> Bool { m.end <= now }

    /// The meeting happening now, or the next one today.
    var nextMeeting: Meeting? { timedToday.first { $0.end > now } }

    /// Text next to the menu bar icon; nil means "icon only".
    var barTitle: String? {
        guard let m = nextMeeting else { return nil }
        let title = Self.shorten(Self.cleanTitle(m.title), limit: 24)
        if m.start <= now { return "● \(title)" }
        let mins = max(1, Int(ceil(m.start.timeIntervalSince(now) / 60)))
        // Far away: just the start time. Close: the title and a countdown.
        if mins > 30 { return "Next \(m.start.formatted(date: .omitted, time: .shortened))" }
        return "\(title) · \(Self.duration(mins))"
    }

    /// Drops noise so the useful part of a title survives: "[External]" prefixes and "/ name" or "– subtitle" tails.
    static func cleanTitle(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        while t.hasPrefix("["), let close = t.firstIndex(of: "]") {
            t = String(t[t.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        for sep in [" / ", " – ", " — ", " - "] {
            if let r = t.range(of: sep) {
                let head = String(t[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                if !head.isEmpty { t = head }
            }
        }
        return t.isEmpty ? s : t
    }

    static func shorten(_ s: String, limit: Int = 18) -> String {
        s.count > limit ? String(s.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…" : s
    }

    static func duration(_ mins: Int) -> String {
        mins < 60 ? "\(mins)m" : (mins % 60 == 0 ? "\(mins / 60)h" : "\(mins / 60)h \(mins % 60)m")
    }

    /// Opens the meeting happening now, or the next one today.
    func joinNext() {
        if let m = nextMeeting { open(m) }
    }

    // MARK: Opening links

    func open(_ m: Meeting) {
        guard let url = Self.destination(for: m) else { return }
        Self.launch(url)
    }

    /// Opens a meeting link in its desktop app (Zoom, Teams, Meet, Webex) when installed; otherwise in the browser.
    static func launch(_ url: URL) {
        let ws = NSWorkspace.shared
        let host = (url.host ?? "").lowercased()
        var appURL: URL?
        var target = url
        if host.hasSuffix("teams.microsoft.com") || host.hasSuffix("teams.live.com") {
            appURL = ["com.microsoft.teams2", "com.microsoft.teams"].compactMap { ws.urlForApplication(withBundleIdentifier: $0) }.first
            if appURL != nil, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                c.scheme = "msteams"
                if let t = c.url { target = t }
            }
        } else if host == "meet.google.com" {
            let home = NSHomeDirectory()
            appURL = ["/Applications/Google Meet.app", "\(home)/Applications/Chrome Apps.localized/Google Meet.app", "\(home)/Applications/Google Meet.app"]
                .first { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
        } else if host.hasSuffix("webex.com") {
            appURL = ws.urlForApplication(withBundleIdentifier: "Cisco-Systems.Spark")
        }
        if let app = appURL {
            let cfg = NSWorkspace.OpenConfiguration()
            ws.open([target], withApplicationAt: app, configuration: cfg) { _, error in
                if error != nil { ws.open(url) }   // app couldn't take it: fall back to the browser
            }
        } else {
            ws.open(target)
        }
    }

    /// Zoom links go straight to the Zoom app when it's installed; everything else opens in the default browser.
    static func destination(for m: Meeting) -> URL? {
        guard let target = m.target else { return nil }
        if m.kind == .zoom, NSWorkspace.shared.urlForApplication(withBundleIdentifier: "us.zoom.xos") != nil,
           let app = zoomAppURL(from: target) { return app }
        return target
    }

    static func zoomAppURL(from url: URL) -> URL? {
        let parts = url.pathComponents
        guard let i = parts.firstIndex(of: "j"), parts.count > i + 1, let host = url.host else { return nil }
        var c = URLComponents()
        c.scheme = "zoommtg"; c.host = host; c.path = "/join"
        var q = [URLQueryItem(name: "action", value: "join"), URLQueryItem(name: "confno", value: parts[i + 1])]
        if let pwd = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "pwd" })?.value {
            q.append(URLQueryItem(name: "pwd", value: pwd))
        }
        c.queryItems = q
        return c.url
    }
}
