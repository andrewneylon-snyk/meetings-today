import Foundation

enum LinkKind {
    case meet, zoom, teams, webex, other, event

    /// Name of the bundled logo image (Resources/svc-<name>.png).
    var logoName: String {
        switch self {
        case .meet: return "meet"
        case .zoom: return "zoom"
        case .teams: return "teams"
        case .webex: return "webex"
        case .other: return "link"
        case .event: return "event"
        }
    }

    var hint: String {
        switch self {
        case .meet: return "Meet"
        case .zoom: return "Zoom"
        case .teams: return "Teams"
        case .webex: return "Webex"
        case .other: return "Link"
        case .event: return "Event"
        }
    }
}

struct Meeting: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let videoLink: URL?
    let eventLink: URL?
    let attendeeEmails: [String]
    let description: String
    /// True when at least one attendee is outside my own email domain (a customer call).
    let isExternal: Bool

    var kind: LinkKind {
        guard let host = videoLink?.host?.lowercased() else { return .event }
        if host.hasSuffix("meet.google.com") { return .meet }
        if host.hasSuffix("zoom.us") || host.hasSuffix("zoom.com") { return .zoom }
        if host.hasSuffix("teams.microsoft.com") || host.hasSuffix("teams.live.com") || host.hasSuffix("teams.microsoft.us") { return .teams }
        if host.hasSuffix("webex.com") { return .webex }
        return .other
    }

    /// What clicking this meeting opens: the video link if there is one, else the event page.
    var target: URL? { videoLink ?? eventLink }
}

/// The raw shape Claude returns for each event.
struct RawEvent: Decodable {
    let id: String?
    let title: String?
    let start: String
    let end: String?
    let allDay: Bool?
    let declined: Bool?
    let videoLink: String?
    let eventType: String?
    let conferenceUrl: String?
    let hangoutLink: String?
    let location: String?
    let htmlLink: String?
    let attendeeEmails: [String]?
    let description: String?
}

struct RawCalendar: Decodable {
    let myEmail: String?
    let events: [RawEvent]
}
