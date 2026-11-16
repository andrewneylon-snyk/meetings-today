import Foundation

enum CalendarError: Error {
    case claudeMissing
    case offline
    case notSignedIn
    case signInExpired
    case badResponse
    case timedOut

    /// Short, friendly text shown in the menu.
    var message: String {
        switch self {
        case .claudeMissing:
            return "Can't find Claude on this Mac. Install Claude Code, then click Refresh."
        case .offline:
            return "No internet connection. Will retry automatically."
        case .signInExpired:
            return "Claude's sign-in expired. Open Terminal, run: claude  then type /login. Then click Refresh."
        case .notSignedIn:
            return "Couldn't reach Google Calendar. Open Claude, sign in, connect Google Calendar, then click Refresh."
        case .badResponse:
            return "Got an unexpected answer from Claude. Click Refresh to try again."
        case .timedOut:
            return "Claude took too long to answer. Click Refresh to try again."
        }
    }
}

struct CalendarService {
    // Read-only calendar tools only. Anything that could change the calendar is blocked.
    private static let prefix = "mcp__claude_ai_Google_Calendar__"
    private static let allowed = ["list_events", "get_event", "list_calendars"].map { prefix + $0 }
    private static let blocked = ["create_event", "update_event", "delete_event", "respond_to_event"].map { prefix + $0 }

    // MARK: Finding the Claude command

    static func findClaude() -> String? {
        let home = NSHomeDirectory()
        let candidates = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
        if let hit = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) { return hit }
        // Fall back to asking the user's shell where it lives.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "command -v claude"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return FileManager.default.isExecutableFile(atPath: s) ? s : nil
    }

    // MARK: Running Claude in the background

    /// Runs `claude` and returns what it printed. Never blocks the menu bar.
    static func runClaude(arguments: [String], timeout: TimeInterval) async throws -> Data {
        guard let exe = findClaude() else { throw CalendarError.claudeMissing }
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = arguments
                p.currentDirectoryURL = FileManager.default.temporaryDirectory
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = (env["PATH"] ?? "") + ":\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin"
                p.environment = env
                let out = Pipe()
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                p.standardInput = FileHandle.nullDevice

                var timedOut = false
                let killer = DispatchWorkItem { timedOut = true; p.terminate() }
                do { try p.run() } catch { cont.resume(throwing: CalendarError.claudeMissing); return }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                killer.cancel()
                if timedOut { cont.resume(throwing: CalendarError.timedOut) } else { cont.resume(returning: data) }
            }
        }
    }

    /// Pulls the "result" text out of `claude --output-format json`.
    private static func resultText(from data: Data) throws -> String {
        guard let start = data.firstIndex(of: UInt8(ascii: "{")),
              let obj = try? JSONSerialization.jsonObject(with: data[start...]) as? [String: Any],
              let result = obj["result"] as? String else { throw CalendarError.badResponse }
        if (obj["is_error"] as? Bool) == true {
            let lower = result.lowercased()
            let authProblem = ["authenticate", "oauth", "log in", "login", "expired", "unauthorized"].contains { lower.contains($0) }
            throw authProblem ? CalendarError.signInExpired : CalendarError.notSignedIn
        }
        return result
    }

    // MARK: Fetching meetings

    /// Fetches meetings from midnight today to midnight the day after tomorrow (today + tomorrow).
    /// One day at a time, in parallel: smaller requests are far less likely to drop events than one big one.
    static func fetchMeetings(now: Date = Date()) async throws -> [Meeting] {
        let cal = Calendar.current
        let day0 = cal.startOfDay(for: now)
        let day1 = cal.date(byAdding: .day, value: 1, to: day0)!
        let day2 = cal.date(byAdding: .day, value: 2, to: day0)!
        async let today = fetchRange(from: day0, to: day1, now: now)
        async let tomorrow = fetchRange(from: day1, to: day2, now: now)
        let all = try await today + tomorrow
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }

    private static func fetchRange(from: Date, to: Date, now: Date) async throws -> [Meeting] {
        let iso = ISO8601DateFormatter()
        iso.timeZone = .current
        iso.formatOptions = [.withInternetDateTime]

        let prompt = """
        Fetch my Google Calendar events from \(iso.string(from: from)) to \(iso.string(from: to)) from my primary calendar, \
        using only the read-only calendar tools. Include EVERY event the calendar returns for that window — all-day events, short ones, declined ones — and never skip or merge any. \
        Reply with ONLY a JSON object (no prose, no code fences) shaped like \
        {"myEmail": "<my own email address>", "events": [ ... ]}. \
        Each event: {"id","title","start" (ISO 8601 with offset, or YYYY-MM-DD if all-day),"end" (same format),\
        "allDay" (bool),"declined" (true exactly when the attendee entry marked self=true, or my own email, has responseStatus "declined"; check it for every single event),\
        "videoLink" (the video-call URL — Google Meet, Zoom, Microsoft Teams, Webex or similar. Check IN THIS ORDER: conferenceData (conferenceUrl, or the entryPoints item whose type is video, its uri), then hangoutLink, then location, then the FULL description. Many events keep their Meet link ONLY in conferenceData with nothing in the description, so never answer null for an event that has conferenceData or hangoutLink; use null only when none of these hold a link),\
        "eventType" (copy the event's eventType as returned, else null),"conferenceUrl" (copy conferenceData.conferenceUrl or the video entry point uri EXACTLY as the tool returned it, else null),"hangoutLink" (copy as returned, else null),"location" (copy as returned, else null),"htmlLink" (link to the event in Google Calendar),"attendeeEmails" (array of strings),\
        "description" (first 1200 characters, plain text, or "")}.
        """

        let args = ["-p", prompt, "--model", "sonnet", "--output-format", "json", "--max-turns", "8",
                    "--no-session-persistence",
                    "--allowedTools", allowed.joined(separator: ","),
                    "--disallowedTools", blocked.joined(separator: ",")]
        let data = try await runClaude(arguments: args, timeout: 150)
        let text = try resultText(from: data)
        return try parse(text, now: now)
    }

    // MARK: Parsing

    static func parse(_ text: String, now: Date) throws -> [Meeting] {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b,
              let raw = try? JSONDecoder().decode(RawCalendar.self, from: Data(text[a...b].utf8)) else {
            throw CalendarError.badResponse
        }
        let myDomain = raw.myEmail?.split(separator: "@").last.map { String($0).lowercased() }
        var meetings: [Meeting] = []
        for e in raw.events {
            if e.declined == true { continue }
            // Working-location events ("Home", "Office") are hidden on purpose; other all-day events still show.
            if e.eventType?.uppercased() == "WORKING_LOCATION" { continue }
            if (e.allDay ?? !e.start.contains("T")), e.title?.trimmingCharacters(in: .whitespaces).lowercased() == "home" { continue }
            let allDay = e.allDay ?? !e.start.contains("T")
            guard let start = parseDate(e.start, allDay: allDay) else { continue }
            let end = e.end.flatMap { parseDate($0, allDay: allDay) } ?? start.addingTimeInterval(allDay ? 86400 : 1800)
            let emails = (e.attendeeEmails ?? []).map { $0.lowercased() }
            let people = emails.filter { !$0.hasSuffix("calendar.google.com") }
            let external = myDomain.map { d in people.contains { $0.split(separator: "@").last.map(String.init) != d } } ?? false
            let desc = e.description ?? ""
            let link = validURL(e.videoLink) ?? validURL(e.conferenceUrl) ?? validURL(e.hangoutLink)
                ?? findVideoLink(in: (e.location ?? "") + " " + desc + " " + (e.title ?? ""))
            meetings.append(Meeting(
                id: e.id ?? UUID().uuidString, title: (e.title?.isEmpty == false ? e.title! : "(No title)"),
                start: start, end: end, allDay: allDay, videoLink: link, eventLink: validURL(e.htmlLink),
                attendeeEmails: emails, description: desc, isExternal: external))
        }
        return meetings.sorted { $0.start < $1.start }
    }

    private static func validURL(_ s: String?) -> URL? {
        guard let s, let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
        return u
    }

    private static func findVideoLink(in text: String) -> URL? {
        let pattern = #"https://([\w.-]*zoom\.(us|com)/[^\s<>"')]+|meet\.google\.com/[^\s<>"')]+|teams\.(microsoft|live)\.com/[^\s<>"')]+|[\w.-]*webex\.com/[^\s<>"')]+)"#
        guard let r = text.range(of: pattern, options: .regularExpression) else { return nil }
        return URL(string: String(text[r]))
    }

    private static func parseDate(_ s: String, allDay: Bool) -> Date? {
        if allDay || !s.contains("T") {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.date(from: String(s.prefix(10)))
        }
        let f1 = ISO8601DateFormatter(); f1.formatOptions = [.withInternetDateTime]
        let f2 = ISO8601DateFormatter(); f2.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f1.date(from: s) ?? f2.date(from: s)
    }
}
