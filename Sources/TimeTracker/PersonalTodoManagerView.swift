//
//  PersonalTodoManagerView.swift
//  Tend
//
//  In-app editor for personal todos. The list lives in Application Support as
//  JSON, never in the calendar; a slot is a start/end stored on the list row.
//

import SwiftUI

struct PersonalTodoManagerView: View {
    @ObservedObject var calendarManager: CalendarManager
    @Environment(\.dismiss) var dismiss

    @State private var drafts: [TodoDraft] = []
    @State private var removedIDs: [String] = []
    @State private var isLoading = true
    @State private var isSaving = false

    private struct TodoDraft: Identifiable {
        let id: String
        var eventID: String?
        var title: String
        var hasSlot: Bool
        var start: Date
        var end: Date
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Personal Todos")
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            if isLoading {
                VStack {
                    Spacer()
                    Text("Loading…").font(.caption).foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if drafts.isEmpty {
                VStack {
                    Spacer()
                    Text("No personal todos. Add one below.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(drafts.indices, id: \.self) { index in
                            row(at: index)
                            if index < drafts.count - 1 {
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                }
            }

            Divider()

            HStack(spacing: 12) {
                Button(action: addTodo) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Text("Add Todo")
                    }
                    .font(.caption)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)

                Spacer()

                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    .font(.caption)
                    .keyboardShortcut(.cancelAction)

                Button(action: save) {
                    Text(isSaving ? "Saving…" : "Save")
                }
                .buttonStyle(.borderedProminent)
                .tint(.primary)
                .controlSize(.small)
                .disabled(isSaving || isLoading)
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 440, height: 340)
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear(perform: load)
    }

    // MARK: - Row

    private func row(at index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Todo", text: $drafts[index].title)
                    .textFieldStyle(.plain)
                    .font(.callout)

                Button(action: { delete(at: index) }) {
                    Image(systemName: "minus.circle")
                        .foregroundColor(.secondary)
                        .font(.caption)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Toggle("slot", isOn: $drafts[index].hasSlot)
                    .toggleStyle(.checkbox)
                    .font(.caption)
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
                        .font(.caption)
                        .foregroundColor(.secondary)
                    DatePicker("", selection: $drafts[index].end,
                               displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                        .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Loading

    private func load() {
        Task {
            let todos = await calendarManager.editablePersonalTodos()
            await MainActor.run {
                drafts = todos.map { todo in
                    let start = todo.startDate ?? Self.defaultStart
                    let end = todo.endDate ?? start.addingTimeInterval(3600)
                    return TodoDraft(id: todo.id,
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
        drafts.insert(TodoDraft(id: UUID().uuidString,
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
                dismiss()
            }
        }
    }
}
