import SwiftUI
import AppKit
import Combine

// ---- the Notes tab: a to-do list and a scratchpad, saved on this Mac ----
struct Todo: Codable, Identifiable {
    var id = UUID()
    var text: String
    var done = false
}

final class NotesStore: ObservableObject {
    static let shared = NotesStore()
    @Published var todos: [Todo] = {
        guard let d = UserDefaults.standard.data(forKey: "notes.todos"),
              let t = try? JSONDecoder().decode([Todo].self, from: d) else { return [] }
        return t
    }()
    @Published var note: String = UserDefaults.standard.string(forKey: "notes.text") ?? ""
    var subs: [AnyCancellable] = []
    init() {
        subs.append($todos.dropFirst().sink { t in
            if let d = try? JSONEncoder().encode(t) { UserDefaults.standard.set(d, forKey: "notes.todos") }
        })
        subs.append($note.dropFirst().sink { n in UserDefaults.standard.set(n, forKey: "notes.text") })
    }
    @Published var draft = ""
    @Published var showNote = false

    func add() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return }
        withAnimation(.easeOut(duration: 0.2)) { todos.insert(Todo(text: t), at: 0) }
        draft = ""
    }
}

struct NotesView: View {
    @ObservedObject var s = NotesStore.shared
    @ObservedObject var a = Agenda.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                NotesTab(title: "To-do", on: !s.showNote) { s.showNote = false }
                NotesTab(title: "Note", on: s.showNote) { s.showNote = true }
                Spacer()
                if !s.showNote { ListPicker() }
                if !s.showNote && !a.useReminders && s.todos.contains(where: { $0.done }) {
                    Button(action: { withAnimation { s.todos.removeAll { $0.done } } }) {
                        Text("Clear done").font(mono(10.5)).foregroundColor(dim)
                    }
                    .buttonStyle(Press())
                }
            }
            if s.showNote {
                TextEditor(text: $s.note)
                    .font(mono(12))
                    .foregroundColor(.white)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
                    .frame(height: 128)
            } else {
                HStack(spacing: 6) {
                    TextField("", text: $s.draft, prompt: Text(a.useReminders ? "Add to \(a.currentList?.title ?? "Reminders") and press Return" : "Add a to-do and press Return").foregroundColor(dim))
                        .textFieldStyle(.plain)
                        .font(mono(12))
                        .foregroundColor(.white)
                        .onSubmit { addTodo() }
                    Button(action: { addTodo() }) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 15)).foregroundColor(amber)
                    }
                    .buttonStyle(Press())
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                      if a.useReminders {
                        // your Reminders list: tick one to complete it there too
                        if a.listItems.isEmpty {
                            Text("Nothing to do. Nice.").font(mono(11.5)).foregroundColor(dim).padding(.top, 6)
                        }
                        ForEach(Array(a.listItems.enumerated()), id: \.offset) { _, r in
                            HStack(spacing: 8) {
                                Button(action: { a.complete(r) }) {
                                    Image(systemName: "circle").font(.system(size: 13, weight: .semibold)).foregroundColor(amber)
                                }
                                .buttonStyle(Press())
                                .help("Mark as done in Reminders")
                                Text(r.title ?? "").font(mono(12)).foregroundColor(.white).lineLimit(1)
                                Spacer(minLength: 4)
                                if let d = r.dueDateComponents?.date {
                                    Text(clockString(d, Calendar.current.isDateInToday(d) ? "'Today'" : "d MMM"))
                                        .font(mono(10.5)).foregroundColor(d < Date() ? Color(red: 1, green: 0.4, blue: 0.4) : dim)
                                }
                            }
                            .frame(height: 24)
                        }
                      } else {
                        if s.todos.isEmpty {
                            Text("Nothing to do. Nice.").font(mono(11.5)).foregroundColor(dim).padding(.top, 6)
                        }
                        ForEach(s.todos) { t in
                            HStack(spacing: 8) {
                                Button(action: {
                                    if let i = s.todos.firstIndex(where: { $0.id == t.id }) {
                                        withAnimation(.easeOut(duration: 0.15)) { s.todos[i].done.toggle() }
                                        if s.todos[i].done { celebrate("confetti.done") }
                                    }
                                }) {
                                    Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 13, weight: .semibold)).foregroundColor(t.done ? dim : amber)
                                }
                                .buttonStyle(Press())
                                Text(t.text).font(mono(12)).foregroundColor(t.done ? dim : .white).strikethrough(t.done).lineLimit(1)
                                Spacer(minLength: 4)
                                Button(action: { withAnimation { s.todos.removeAll { $0.id == t.id } } }) {
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundColor(dim)
                                }
                                .buttonStyle(Press())
                            }
                            .frame(height: 24)
                        }
                      }
                    }
                }
                .frame(height: 90)
            }
        }
        .padding(.horizontal, 22)
        .onAppear { a.refreshList() }
    }

    func addTodo() {
        if a.useReminders {
            let t = s.draft.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return }
            a.addToList(t)
            s.draft = ""
        } else {
            s.add()
        }
    }
}

// Which list the To-do tab uses: one of your Reminders lists, or just this Mac
struct ListPicker: View {
    @ObservedObject var a = Agenda.shared
    var body: some View {
        Menu {
            if !a.remOK {
                Button("Use my Reminders…") { a.ask() }
            }
            ForEach(Array(a.reminderLists.enumerated()), id: \.offset) { _, c in
                Button(action: { a.todoList = c.calendarIdentifier }) {
                    if a.useReminders && a.currentList?.calendarIdentifier == c.calendarIdentifier {
                        Label(c.title, systemImage: "checkmark")
                    } else {
                        Text(c.title)
                    }
                }
            }
            Divider()
            Button(action: { a.todoList = "local" }) {
                if a.useReminders { Text("Just on this Mac") } else { Label("Just on this Mac", systemImage: "checkmark") }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: a.useReminders ? "checklist" : "laptopcomputer").font(.system(size: 9, weight: .bold))
                Text(a.useReminders ? (a.currentList?.title ?? "Reminders") : "This Mac").font(mono(10.5, .semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
            }
            .foregroundColor(dim)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Choose which list this is")
    }
}

struct NotesTab: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(mono(11, .semibold)).foregroundColor(on ? amber : dim)
                .padding(.horizontal, 9).frame(height: 22)
                .background(Capsule().fill(on ? amber.opacity(0.16) : Color.clear))
        }
        .buttonStyle(Press())
    }
}
