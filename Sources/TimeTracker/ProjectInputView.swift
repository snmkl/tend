//
//  ProjectInputView.swift
//  TimeTracker
//
//  Project selector: filter field + keyboard-navigable list + description + start.
//  When no projects are configured, falls back to project history (autocomplete).
//

import SwiftUI

struct ProjectInputView: View {
    @State private var projectName    = ""
    @State private var description    = ""
    @State private var highlightedIdx: Int? = nil
    @State private var projectFieldFocused = false  // drives list visibility
    @FocusState private var descriptionFocused: Bool

    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var projectHistory:  ProjectHistoryManager
    let onStartTracking: (String, String) -> Void

    private var activeProjects: [ProjectDefinition] {
        calendarManager.currentMonthProjects.filter { $0.isActive }
    }

    private var listRows: [String] {
        let q = projectName.trimmingCharacters(in: .whitespaces).lowercased()
        if !activeProjects.isEmpty {
            let names = q.isEmpty
                ? activeProjects.map { $0.name }
                : activeProjects.filter { $0.name.lowercased().contains(q) }.map { $0.name }
            return names
        } else {
            return Array(projectHistory.getSuggestions(matching: projectName).prefix(8))
        }
    }

    // List is visible only while the project field has focus
    private var showList: Bool { projectFieldFocused && !listRows.isEmpty }

    private var canStart: Bool {
        !projectName.trimmingCharacters(in: .whitespaces).isEmpty &&
        !description.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {

            // ── Project filter + list ──────────────────────────────
            VStack(alignment: .leading, spacing: 4) {
                KeyboardAwareTextField(
                    text: $projectName,
                    placeholder: "Project…",
                    autoFocus: true,
                    onNavigateUp:   navigateUp,
                    onNavigateDown: navigateDown,
                    onTabKey:       selectAndAdvance,
                    onSubmit:       selectAndAdvance,
                    onFocusChange:  { projectFieldFocused = $0 }
                )
                .frame(maxWidth: .infinity, minHeight: 24)
                .onChange(of: projectName) { _ in highlightedIdx = nil }

                if showList {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(listRows.indices, id: \.self) { idx in
                                rowButton(listRows[idx], highlighted: highlightedIdx == idx)
                            }
                        }
                    }
                    .frame(maxHeight: 112)
                    .background(Color.white.opacity(0.65))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.tendTertiary.opacity(0.5), lineWidth: 1)
                    )
                }
            }

            // ── Description ───────────────────────────────────────
            KeyboardAwareTextField(
                text: $description,
                placeholder: "What are you working on?",
                autoFocus: false,
                onTabKey:  startIfValid,
                onSubmit:  startIfValid
            )
            .frame(maxWidth: .infinity, minHeight: 24)
            .focused($descriptionFocused)

            // ── Start button ──────────────────────────────────────
            Button(action: startIfValid) {
                Text("Start Tracking")
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.tendBrown)
            .controlSize(.regular)
            .disabled(!canStart)
            .keyboardShortcut(.return, modifiers: [.command])
        }
        .onAppear {
            calendarManager.refreshCurrentMonthProjects()
            // autoFocus means the project field will receive focus immediately
            projectFieldFocused = true
        }
    }

    // MARK: - Row

    private func rowButton(_ name: String, highlighted: Bool) -> some View {
        Button(action: { select(name) }) {
            HStack {
                Text(name)
                    .font(.callout)
                    .foregroundColor(.tendDark)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(highlighted ? Color.tendBrown.opacity(0.10) : Color.clear)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Keyboard navigation

    private func navigateUp() {
        let n = listRows.count; guard n > 0 else { return }
        highlightedIdx = ((highlightedIdx ?? n) - 1 + n) % n
    }

    private func navigateDown() {
        let n = listRows.count; guard n > 0 else { return }
        highlightedIdx = ((highlightedIdx ?? -1) + 1) % n
    }

    private func selectAndAdvance() {
        if let idx = highlightedIdx, idx < listRows.count {
            select(listRows[idx])
        } else if !listRows.isEmpty {
            select(listRows[0])
        } else {
            descriptionFocused = true
        }
    }

    private func select(_ name: String) {
        projectName    = name
        highlightedIdx = nil
        // Moving focus away closes the list via onFocusChange
        DispatchQueue.main.async { descriptionFocused = true }
    }

    // MARK: - Submit

    private func startIfValid() {
        let project = projectName.trimmingCharacters(in: .whitespaces)
        let desc    = description.trimmingCharacters(in: .whitespaces)
        guard !project.isEmpty && !desc.isEmpty else { return }
        onStartTracking(project, desc)
        projectHistory.recordProject(project)
        projectName = ""
        description = ""
    }
}
