//
//  PersonalTodoManagerView.swift
//  Tend
//
//  Todo editor, shown inside the popover. The list is stored as JSON in
//  Application Support; a slot is a start/end on the row.
//

import SwiftUI

struct TodoSettingsPage: View {
    @ObservedObject var calendarManager: CalendarManager
    let onBack: () -> Void

    @State private var drafts: [Draft] = []
    @State private var removedIDs: [String] = []
    @State private var isLoading = true
    @State private var isSaving = false

    private struct Draft: Identifiable {
        let id: String
        var eventID: String?
        var title: String
        var hasSlot: Bool
        var start: Date
        var end: Date
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("TODOS")
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(1)
                    .foregroundColor(.bTextDim)
                Spacer()
                Button(action: onBack) {
                    Text("back")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }

            Rectangle()
                .fill(Color.bBorder)
                .frame(height: 1)
                .padding(.vertical, 2)

            if isLoading {
                Text("Loading…")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            } else if drafts.isEmpty {
                Text("No todos.")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(drafts.indices, id: \.self) { index in
                            row(at: index)
                        }
                    }
                }
                .frame(maxHeight: 300)
            }

            HStack(spacing: 10) {
                Button(action: addTodo) {
                    Text("+ add")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bText)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)

                Spacer()

                if isSaving {
                    Text("saving…")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }

                Button(action: save) {
                    Text("save")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bText)
                }
                .buttonStyle(.plain)
                .disabled(isSaving || isLoading)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear(perform: load)
    }

    // MARK: - Row

    private func row(at index: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Color.bInputBg
                    KeyboardAwareTextField(
                        text: $drafts[index].title,
                        placeholder: "Todo",
                        isFlat: true,
                        autoFocus: false
                    )
                    .padding(.horizontal, 6)
                }
                .frame(height: 26)
                .overlay(Rectangle().stroke(Color.bBorder, lineWidth: 1))

                Button(action: { delete(at: index) }) {
                    Text("−")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Toggle("slot", isOn: $drafts[index].hasSlot)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10, design: .monospaced))
                    .onChange(of: drafts[index].hasSlot) { on in
                        if on, drafts[index].end <= drafts[index].start {
                            drafts[index].end = drafts[index].start.addingTimeInterval(3600)
                        }
                    }

                if drafts[index].hasSlot {
                    DatePicker("", selection: $drafts[index].start,
                               displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                        .controlSize(.small)
                    Text("–")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.bTextDim)
                    DatePicker("", selection: $drafts[index].end,
                               displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                        .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Loading

    private func load() {
        Task {
            let todos = await calendarManager.editablePersonalTodos()
            await MainActor.run {
                drafts = todos.map { todo in
                    let start = todo.startDate ?? Self.defaultStart
                    let end = todo.endDate ?? start.addingTimeInterval(3600)
                    return Draft(id: todo.id,
                                 eventID: todo.id,
                                 title: todo.title,
                                 hasSlot: todo.startDate != nil,
                                 start: start,
                                 end: end)
                }
                isLoading = false
            }
        }
    }

    private static var defaultStart: Date {
        let cal = Calendar.current
        return cal.date(bySettingHour: 19, minute: 0, second: 0, of: Date()) ?? Date()
    }

    // MARK: - Editing

    private func addTodo() {
        let start = Self.defaultStart
        drafts.insert(Draft(id: UUID().uuidString,
                            eventID: nil,
                            title: "",
                            hasSlot: false,
                            start: start,
                            end: start.addingTimeInterval(3600)),
                      at: 0)
    }

    private func delete(at index: Int) {
        if let id = drafts[index].eventID { removedIDs.append(id) }
        drafts.remove(at: index)
    }

    private func save() {
        isSaving = true
        let deleted = removedIDs

        Task {
            for id in deleted {
                _ = await calendarManager.deletePersonalTodo(id: id)
            }

            for draft in drafts {
                let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                var end = draft.end
                if draft.hasSlot, end <= draft.start {
                    end = draft.start.addingTimeInterval(3600)
                }
                _ = await calendarManager.savePersonalTodo(id: draft.eventID,
                                                           title: title,
                                                           start: draft.hasSlot ? draft.start : nil,
                                                           end: draft.hasSlot ? end : nil)
            }

            calendarManager.refreshPersonalTodos()
            await MainActor.run {
                isSaving = false
                onBack()
            }
        }
    }
}
