import SwiftUI
import AppKit
import EventKit

// ---- calendar events and reminders for the Today tab ----
final class Agenda: ObservableObject {
    static let shared = Agenda()
    let store = EKEventStore()
    @Published var events: [EKEvent] = []
    @Published var reminders: [EKReminder] = []
    @Published var asked = false
    @Published var monthOffset = 0      // the little calendar: 0 = this month, -1 last month…
    // The Notes tab's to-do list can be one of your Reminders lists
    @Published var listItems: [EKReminder] = []
    @Published var todoList: String = UserDefaults.standard.string(forKey: "todo.list") ?? "" {   // "" = pick automatically, "local" = just on this Mac
        didSet { UserDefaults.standard.set(todoList, forKey: "todo.list"); refreshList() }
    }
    var reminderLists: [EKCalendar] { return remOK ? store.calendars(for: .reminder) : [] }
    var useReminders: Bool { return remOK && todoList != "local" }
    // The chosen list, or one called "To do", or your default Reminders list
    var currentList: EKCalendar? {
        guard remOK else { return nil }
        if !todoList.isEmpty, let c = store.calendar(withIdentifier: todoList) { return c }
        let lists = store.calendars(for: .reminder)
        return lists.first { $0.title.lowercased().replacingOccurrences(of: "-", with: " ").hasPrefix("to do") }
            ?? store.defaultCalendarForNewReminders() ?? lists.first
    }
    var calOK: Bool { return EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var remOK: Bool { return EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.refresh(); self?.refreshList() }
    }

    func ask() {
        asked = true
        store.requestFullAccessToEvents { _, _ in
            self.store.requestFullAccessToReminders { _, _ in DispatchQueue.main.async { self.refresh(); self.refreshList() } }
        }
    }

    func refresh() {
        let cal = Calendar.current
        let now = Date()
        let endTomorrow = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now)) ?? now
        if calOK {
            let p = store.predicateForEvents(withStart: now.addingTimeInterval(-30 * 60), end: endTomorrow, calendars: nil)
            let list = store.events(matching: p).filter { !$0.isAllDay && $0.endDate > now }.sorted { $0.startDate < $1.startDate }
            events = Array(list.prefix(4))
        }
        if remOK {
            let endToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
            let p = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: endToday, calendars: nil)
            store.fetchReminders(matching: p) { r in
                let list = (r ?? []).sorted { ($0.dueDateComponents?.date ?? .distantPast) < ($1.dueDateComponents?.date ?? .distantPast) }
                DispatchQueue.main.async { self.reminders = Array(list.prefix(4)) }
            }
        }
    }

    // every timed event today, for the lock screen's Day timeline
    func todayEvents() -> [EKEvent] {
        guard calOK else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { !$0.isAllDay }.sorted { $0.startDate < $1.startDate }
    }

    func refreshList() {
        guard useReminders, let list = currentList else { listItems = []; return }
        let p = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])
        store.fetchReminders(matching: p) { r in
            let sorted = (r ?? []).sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
            DispatchQueue.main.async { self.listItems = sorted }
        }
    }

    func addToList(_ text: String) {
        guard let list = currentList else { return }
        let r = EKReminder(eventStore: store)
        r.title = text
        r.calendar = list
        try? store.save(r, commit: true)
        refreshList()
    }

    func complete(_ r: EKReminder) {
        r.isCompleted = true
        try? store.save(r, commit: true)
        model.toast("checkmark.circle.fill", "Done", r.title ?? "")
        celebrate("confetti.done")
        refresh()
        refreshList()
    }
}

// Today tab layout (Settings > Notch Layout): "both", "list" or "month"
func agendaStyle() -> String { return UserDefaults.standard.string(forKey: "today.style") ?? "both" }
func agendaItemCount() -> Int {
    let a = Agenda.shared
    return max(1, min(4, a.events.count + a.reminders.count))
}
func agendaHeight() -> CGFloat {
    let a = Agenda.shared
    if !a.calOK && !a.remOK { return 90 }
    let list: CGFloat = 24 + CGFloat(agendaItemCount()) * 44
    let month: CGFloat = 24 + 16 + CGFloat((monthCells(Agenda.shared.monthOffset).count + 6) / 7) * 19
    switch agendaStyle() {
    case "list": return list
    case "month": return month
    default: return max(list, month)
    }
}

func eventTime(_ e: EKEvent) -> String {
    let now = Date()
    if e.startDate <= now { return "Now" }
    let mins = Int(e.startDate.timeIntervalSince(now) / 60)
    if mins < 60 { return "in \(max(1, mins))m" }
    let df = DateFormatter()
    df.dateFormat = Calendar.current.isDateInToday(e.startDate) ? "HH:mm" : "EEE HH:mm"
    return df.string(from: e.startDate)
}

func timeRange(_ e: EKEvent) -> String {
    let df = DateFormatter()
    df.dateFormat = "HH:mm"
    let day = Calendar.current.isDateInToday(e.startDate) ? "" : (Calendar.current.isDateInTomorrow(e.startDate) ? "Tomorrow " : "")
    return day + df.string(from: e.startDate) + " – " + df.string(from: e.endDate)
}

// The Today tab, laid out like Droppy's: your day as cards on the left, the month on the right
struct TodayView: View {
    @ObservedObject var m: Model
    @ObservedObject var a = Agenda.shared
    @AppStorage("today.style") var style = "both"
    @AppStorage("today.week") var showWeek = true
    var body: some View {
        Group {
            if !a.calOK && !a.remOK {
                VStack(spacing: 8) {
                    Image(systemName: "calendar").font(.system(size: 20, weight: .semibold)).foregroundColor(amber)
                    Text("Show your events, reminders and the month here").font(mono(12, .semibold)).foregroundColor(.white)
                    Button(action: { a.ask() }) {
                        Text("Allow Calendar & Reminders").font(mono(11.5, .semibold)).foregroundColor(.black)
                            .padding(.horizontal, 12).frame(height: 26).background(Capsule().fill(amber))
                    }
                    .buttonStyle(Press())
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    if style != "month" { dayList }
                    if style != "list" {
                        MiniMonth()
                            .frame(width: style == "month" ? nil : 196)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .onAppear { a.refresh() }
    }

    // reminders fill whatever room the events leave (4 cards in all)
    var remindersShown: [EKReminder] { return Array(a.reminders.prefix(max(0, 4 - min(a.events.count, 4)))) }

    var dayList: some View {
        let now = Date()
        let cal = Calendar.current
        return VStack(alignment: .leading, spacing: 4) {
            // WED 25  W48   +
            HStack(spacing: 5) {
                Text(clockString(now, "EEE").uppercased()).font(mono(12, .heavy)).foregroundColor(amber)
                Text(clockString(now, "d")).font(mono(12, .heavy)).foregroundColor(.white)
                if showWeek {
                    Text("W\(cal.component(.weekOfYear, from: now))").font(mono(11, .bold)).foregroundColor(amber.opacity(0.55))
                }
                Spacer(minLength: 0)
                Button(action: openCalendar) {
                    Image(systemName: "plus").font(.system(size: 9, weight: .bold)).foregroundColor(.white)
                        .frame(width: 18, height: 18).background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(Press())
                .help("Open Calendar to add an event")
            }
            .frame(height: 20)
            if a.events.isEmpty && a.reminders.isEmpty {
                card(Color.white.opacity(0.3)) {
                    Text("Nothing else today").font(mono(12, .semibold)).foregroundColor(.white)
                    Text("Enjoy the free time").font(mono(10.5)).foregroundColor(dim)
                }
            }
            ForEach(Array(a.events.prefix(4).enumerated()), id: \.offset) { _, e in
                let c = Color(cgColor: e.calendar.cgColor)
                Button(action: openCalendar) {
                    card(c) {
                        Text(e.title ?? "Event").font(mono(12, .semibold)).foregroundColor(.white).lineLimit(1)
                        Text(e.startDate <= now ? "Now · until " + clockString(e.endDate, "HH:mm") : timeRange(e))
                            .font(mono(10.5, .medium)).foregroundColor(e.startDate <= now ? amber : c.opacity(0.95)).lineLimit(1)
                    }
                }
                .buttonStyle(Press())
            }
            ForEach(Array(remindersShown.enumerated()), id: \.offset) { _, r in
                Button(action: { a.complete(r) }) {
                    HStack(spacing: 8) {
                        Image(systemName: "circle").font(.system(size: 13, weight: .semibold)).foregroundColor(amber)
                        Text(r.title ?? "Reminder").font(mono(12, .semibold)).foregroundColor(.white).lineLimit(1)
                        Spacer(minLength: 4)
                        if let d = r.dueDateComponents?.date {
                            Text(d < now ? "overdue" : clockString(d, "HH:mm")).font(mono(10.5, .semibold))
                                .foregroundColor(d < now ? Color(red: 1, green: 0.4, blue: 0.4) : dim)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .help("Click to mark as done")
            }
        }
        .frame(maxWidth: .infinity)
    }

    // a rounded card with the calendar's colour down the left side
    func card<C: View>(_ colour: Color, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 8) {
            Capsule().fill(colour).frame(width: 3)
                .padding(.vertical, 7)
            VStack(alignment: .leading, spacing: 2) { content() }
            Spacer(minLength: 0)
        }
        .padding(.leading, 7)
        .padding(.trailing, 10)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(colour.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(colour.opacity(0.18), lineWidth: 0.5))
        .contentShape(Rectangle())
    }
}

// ---- the month, with arrows to look back and ahead ----
func monthDate(_ offset: Int) -> Date {
    let cal = Calendar.current
    let first = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
    return cal.date(byAdding: .month, value: offset, to: first) ?? first
}
func monthCells(_ offset: Int = 0) -> [Int] {
    let cal = Calendar.current
    let first = monthDate(offset)
    let days = cal.range(of: .day, in: .month, for: first)?.count ?? 30
    let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
    return Array(repeating: 0, count: lead) + Array(1...days)
}
func miniMonthHeight() -> CGFloat {
    return 24 + 16 + CGFloat((monthCells(Agenda.shared.monthOffset).count + 6) / 7) * 19
}

struct MiniMonth: View {
    @ObservedObject var a = Agenda.shared
    @AppStorage("today.dimWeekend") var dimWeekend = true
    var body: some View {
        let cal = Calendar.current
        let cells = monthCells(a.monthOffset)
        let rows = (cells.count + 6) / 7
        let isThisMonth = a.monthOffset == 0
        let today = cal.component(.day, from: Date())
        let symbols = cal.veryShortWeekdaySymbols
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 }
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button(action: { withAnimation(.easeOut(duration: 0.18)) { a.monthOffset -= 1 } }) {
                    Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold)).foregroundColor(dim).frame(width: 16, height: 18)
                }
                .buttonStyle(Press())
                Button(action: { withAnimation(.easeOut(duration: 0.18)) { a.monthOffset += 1 } }) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundColor(dim).frame(width: 16, height: 18)
                }
                .buttonStyle(Press())
                if !isThisMonth {
                    Button(action: { withAnimation(.easeOut(duration: 0.18)) { a.monthOffset = 0 } }) {
                        Text("Today").font(mono(10, .semibold)).foregroundColor(dim)
                    }
                    .buttonStyle(Press())
                }
                Spacer(minLength: 0)
                Button(action: openCalendar) {
                    Text(clockString(monthDate(a.monthOffset), isThisMonth ? "MMM" : "MMM yyyy").uppercased())
                        .font(mono(12, .heavy)).foregroundColor(amber)
                }
                .buttonStyle(Press())
                .help("Open Calendar")
            }
            .frame(height: 24)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(symbols[order[i]]).font(mono(9.5, .bold)).foregroundColor(Color.white.opacity(0.75)).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 16)
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { c in
                        let i = r * 7 + c
                        let d = i < cells.count ? cells[i] : 0
                        let isToday = isThisMonth && d == today
                        let weekend = order[c] == 0 || order[c] == 6
                        Text(d == 0 ? "" : "\(d)")
                            .font(mono(10.5, isToday ? .heavy : .semibold))
                            .foregroundColor(isToday ? .white : Color.white.opacity(weekend && dimWeekend ? 0.38 : 0.88))
                            .monospacedDigit()
                            .frame(width: 19, height: 17)
                            .background(Circle().fill(isToday ? amber : Color.clear))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 19)
            }
        }
    }
}
