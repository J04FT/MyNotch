import SwiftUI
import AppKit
import EventKit

// ---- next meeting countdown (Settings > Today & Weather) ----
// Reads the Mac's Calendar (the same permission as the Today tab) and never changes anything in it.
struct Meeting: Equatable {
    let key: String
    let title: String
    let start: Date
    let end: Date
    let link: URL?
}

final class Meetings: ObservableObject {
    static let shared = Meetings()
    @Published var next: Meeting? = nil
    private var dismissed: Set<String> = []       // joined: don't show these again
    private var announced: Set<String> = []       // already popped up (while a timer had the space)

    static var lead: Int {
        let v = UserDefaults.standard.integer(forKey: "meeting.lead")
        return v > 0 ? v : 10
    }

    func clear() { if next != nil { next = nil } }

    // every 20 s while switched on (Modules.swift)
    func tick() {
        let a = Agenda.shared
        guard a.calOK else { clear(); return }
        let now = Date()
        let ahead = Double(Meetings.lead) * 60
        let p = a.store.predicateForEvents(withStart: now.addingTimeInterval(-10 * 60), end: now.addingTimeInterval(ahead + 60), calendars: nil)
        var found: Meeting? = nil
        for e in a.store.events(matching: p).sorted(by: { $0.startDate < $1.startDate }) {
            if e.isAllDay || e.status == .canceled { continue }
            if e.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined { continue }
            // from "lead" minutes before until 5 minutes after it starts
            if e.startDate.timeIntervalSince(now) > ahead || now.timeIntervalSince(e.startDate) >= 5 * 60 || e.endDate <= now { continue }
            let key = (e.eventIdentifier ?? e.title ?? "") + "|\(Int(e.startDate.timeIntervalSince1970))"
            if dismissed.contains(key) { continue }
            found = Meeting(key: key, title: e.title ?? "Meeting", start: e.startDate, end: e.endDate, link: meetingLink(e))
            break
        }
        if next != found { next = found }
        // a timer is using the space beside the camera: say it with a pop-up instead, once
        if let mt = found, model.timerEnd != nil, model.islandOn, !announced.contains(mt.key) {
            announced.insert(mt.key)
            model.toast("video.fill", mt.title, meetingLeft(mt.start, Date()) == "Now" ? "starting now" : "in " + meetingLeft(mt.start, Date()))
        }
    }

    func join(_ mt: Meeting) {
        if let u = mt.link { NSWorkspace.shared.open(u) }
        dismissed.insert(mt.key)
        tick()
    }
}

func meetingLeft(_ start: Date, _ now: Date) -> String {
    let secs = start.timeIntervalSince(now)
    return secs <= 0 ? "Now" : "\(Int((secs / 60).rounded(.up)))m"
}

// The first video call link in the event's link, location or notes
func meetingLink(_ e: EKEvent) -> URL? {
    let text = [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }.joined(separator: "\n")
    guard !text.isEmpty, let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
    for hit in finder.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        guard var url = hit.url else { continue }
        // Outlook often wraps links ("Safe Links"): use the real one inside
        if url.host?.lowercased().hasSuffix("safelinks.protection.outlook.com") == true,
           let real = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
           let u = URL(string: real) { url = u }
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { continue }
        func on(_ d: String) -> Bool { return host == d || host.hasSuffix("." + d) }
        let path = url.path.lowercased()
        if on("zoom.us") && ["/j/", "/my/", "/w/", "/s/"].contains(where: { path.hasPrefix($0) }) { return url }
        if (on("teams.microsoft.com") || on("teams.live.com")) && (path.contains("meetup-join") || path.hasPrefix("/meet/")) { return url }
        if (on("meet.google.com") || on("webex.com") || on("facetime.apple.com")) && path.count > 1 { return url }
    }
    return nil
}

// Shown at the top of the open notch while a meeting is coming up
struct MeetingCard: View {
    let meeting: Meeting
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 5)) { ctx in
            HStack(spacing: 10) {
                Image(systemName: "video.fill").font(.system(size: 13, weight: .bold)).foregroundColor(Color.blue)
                VStack(alignment: .leading, spacing: 1) {
                    Text(meeting.title).font(mono(12.5, .semibold)).foregroundColor(.white).lineLimit(1)
                    Text(detail(ctx.date)).font(mono(10.5)).foregroundColor(dim).lineLimit(1)
                }
                Spacer(minLength: 6)
                if meeting.link != nil {
                    Button(action: { Meetings.shared.join(meeting) }) {
                        Text("Join").font(mono(12, .semibold)).foregroundColor(.black)
                            .padding(.horizontal, 14).frame(height: 24).background(Capsule().fill(Color.green))
                    }
                    .buttonStyle(Press())
                }
            }
            .padding(.horizontal, 18)
        }
    }
    func detail(_ now: Date) -> String {
        let left = meetingLeft(meeting.start, now)
        return clockString(meeting.start, "HH:mm") + " to " + clockString(meeting.end, "HH:mm") + (left == "Now" ? ", now" : ", in " + left)
    }
}
