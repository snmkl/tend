//
//  PersonalTodoView.swift
//  Tend
//
//  Personal mode: todos read from the personal calendar, picked with number keys,
//  then tracked into a time slot. No rate is attached anywhere. Adding a todo is
//  keyboard-only too: `n`, type, Return — "Gym 19:00-20:00" schedules a slot.
//

import SwiftUI

struct PersonalTodoView: View {
    @ObservedObject var calendarManager: CalendarManager
    @Binding var capturingKeys: Bool
    let onStartTracking: (String, String, String?) -> Void
    let onBack: () -> Void

    @State private var selectedID: String?
    @State private var showEditor = false
    @State private var isAdding = false
    @State private var newTitle = ""
    @State private var page = 0
    @StateObject private var keys = KeyMonitor()

    private static let pageSize = 8

    private var todos: [PersonalTodo] { calendarManager.personalTodos }

    private var pageCount: Int {
        max(1, (todos.count + Self.pageSize - 1) / Self.pageSize)
    }

    private var currentPage: Int { min(page, pageCount - 1) }

    private var pageTodos: [PersonalTodo] {
        Array(todos.dropFirst(currentPage * Self.pageSize).prefix(Self.pageSize))
    }

    private var selectedTodo: PersonalTodo? {
        todos.first { $0.id == selectedID }
    }

    var body: some View {
        Group {
            if showEditor {
                TodoSettingsPage(calendarManager: calendarManager) {
                    showEditor = false
                    calendarManager.refreshPersonalTodos()
                }
            } else {
                listContent
            }
        }
        .onAppear {
            calendarManager.refreshPersonalTodos()
            keys.onKey = handleKey
            keys.start()
        }
        .onDisappear {
            keys.stop()
            capturingKeys = false
        }
        .onChange(of: showEditor) { shown in
            // The editor owns the keyboard while it is up
            if shown {
                keys.stop()
            } else {
                keys.onKey = handleKey
                keys.start()
            }
        }
    }

    private var listContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("TODOS")
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(1)
                    .foregroundColor(.bTextDim)

                if pageCount > 1 {
                    pager
                }

                Spacer()
                Button(action: { showEditor = true }) {
                    Text("edit")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
                .buttonStyle(.plain)
                .help("Edit todos  e")
            }

            if isAdding {
                ZStack(alignment: .leading) {
                    Color.bInputBg
                    KeyboardAwareTextField(
                        text: $newTitle,
                        placeholder: "Todo — optional 19:00-20:00 slot",
                        isFlat: true,
                        autoFocus: true,
                        onTabKey: submitNew,
                        onSubmit: submitNew
                    )
                    .padding(.horizontal, 8)
                }
                .frame(maxWidth: .infinity, minHeight: 34)
                .overlay(Rectangle().stroke(Color.bBorder, lineWidth: 1))
            }

            if todos.isEmpty {
                Text("No personal todos in the next week.")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(pageTodos.enumerated()), id: \.element.id) { idx, todo in
                        row(todo, number: idx + 1, selected: todo.id == selectedID)
                    }
                }
                .overlay(Rectangle().stroke(Color.bBorder, lineWidth: 1))
            }

            if selectedTodo != nil {
                startButton
            }
        }
    }

    // MARK: - Pager

    private var pager: some View {
        HStack(spacing: 6) {
            Button(action: { changePage(by: -1) }) {
                Text("‹")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            }
            .buttonStyle(.plain)
            .help("Previous page  0")

            Text("\(currentPage + 1)/\(pageCount)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.bTextDim)

            Button(action: { changePage(by: 1) }) {
                Text("›")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            }
            .buttonStyle(.plain)
            .help("Next page  9")
        }
        .padding(.leading, 2)
    }

    // MARK: - Row

    private func row(_ todo: PersonalTodo, number: Int, selected: Bool) -> some View {
        Button(action: { select(todo) }) {
            HStack(spacing: 8) {
                Text("\(number)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(selected ? .black : .bTextDim)
                    .frame(width: 14, alignment: .trailing)

                if let slot = todo.slotLabel {
                    Text(slot)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(selected ? .black : .bTextDim)
                        .fixedSize()
                }

                Text(todo.title)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(selected ? .black : .bText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(selected ? Color.white : Color.bInputBg)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var startButton: some View {
        Button(action: start) {
            ZStack {
                Rectangle().fill(Color.white)
                Text("START")
                    .font(.system(size: 14, weight: .regular, design: .monospaced))
                    .foregroundColor(.black)
            }
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: [.command])
    }

    // MARK: - Keys

    private func handleKey(_ event: NSEvent) -> Bool {
        if isAdding {
            if event.keyCode == 53 {          // Esc cancels the new todo
                cancelNew()
                return true
            }
            return false                      // everything else belongs to the field
        }

        if event.keyCode == 53 {                  // Esc: clear, then back home
            if selectedID != nil {
                selectedID = nil
            } else {
                onBack()
            }
            return true
        }

        if event.keyCode == 36 {                  // Return starts the picked todo
            guard selectedTodo != nil else { return false }
            start()
            return true
        }

        // Characters only with no modifiers held
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
              let chars = event.charactersIgnoringModifiers?.lowercased() else { return false }

        if chars == "n" { beginNew(); return true }
        if chars == "e" { showEditor = true; return true }

        guard let number = KeyMonitor.number(event), !todos.isEmpty else { return false }

        switch number {
        case 9:
            changePage(by: 1)
            return true
        case 0:
            changePage(by: -1)
            return true
        case 1...Self.pageSize:
            guard number <= pageTodos.count else { return false }
            select(pageTodos[number - 1])
            return true
        default:
            return false
        }
    }

    private func changePage(by delta: Int) {
        guard pageCount > 1 else { return }
        page = ((currentPage + delta) % pageCount + pageCount) % pageCount
        selectedID = nil
    }

    private func beginNew() {
        newTitle = ""
        isAdding = true
        capturingKeys = true
    }

    private func cancelNew() {
        newTitle = ""
        isAdding = false
        capturingKeys = false
    }

    private func submitNew() {
        let parsed = Self.parseTodo(newTitle)
        guard !parsed.title.isEmpty else { return }
        cancelNew()

        Task {
            _ = await calendarManager.savePersonalTodo(id: nil,
                                                       title: parsed.title,
                                                       start: parsed.start,
                                                       end: parsed.end)
            calendarManager.refreshPersonalTodos()
        }
    }

    /// "Gym 19:00-20:00" → title "Gym" with today's slot. No range → unscheduled.
    static func parseTodo(_ text: String) -> (title: String, start: Date?, end: Date?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"\s+(\d{1,2}):(\d{2})\s*[-–—]\s*(\d{1,2}):(\d{2})$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let full = Range(match.range, in: trimmed) else {
            return (trimmed, nil, nil)
        }

        func part(_ index: Int) -> Int? {
            Range(match.range(at: index), in: trimmed).flatMap { Int(trimmed[$0]) }
        }

        guard let h1 = part(1), let m1 = part(2), let h2 = part(3), let m2 = part(4),
              (0...23).contains(h1), (0...59).contains(m1),
              (0...23).contains(h2), (0...59).contains(m2) else {
            return (trimmed, nil, nil)
        }

        let title = String(trimmed[trimmed.startIndex..<full.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let cal = Calendar.current
        let day = cal.startOfDay(for: Date())
        guard let start = cal.date(byAdding: .minute, value: h1 * 60 + m1, to: day),
              let end = cal.date(byAdding: .minute, value: h2 * 60 + m2, to: day),
              end > start, !title.isEmpty else {
            return (trimmed, nil, nil)
        }

        return (title, start, end)
    }

    // MARK: - Selection

    private func select(_ todo: PersonalTodo) {
        selectedID = todo.id
    }

    /// Personal sessions carry no description — the todo is the whole entry.
    private func start() {
        guard let todo = selectedTodo else { return }
        onStartTracking(todo.title, "", todo.id)
        selectedID = nil
    }
}
