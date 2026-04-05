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
    @State private var projectFieldFocused = false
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

    private var showList: Bool { projectFieldFocused && !listRows.isEmpty }

    private var canStart: Bool {
        !projectName.trimmingCharacters(in: .whitespaces).isEmpty &&
        !description.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {

            // ── Project filter + list ──────────────────────────────
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .leading) {
                    Color.bInputBg
                    KeyboardAwareTextField(
                        text: $projectName,
                        placeholder: "Project…",
                        isFlat: true,
                        autoFocus: true,
                        onNavigateUp:   navigateUp,
                        onNavigateDown: navigateDown,
                        onTabKey:       selectAndAdvance,
                        onSubmit:       selectAndAdvance,
                        onFocusChange:  { projectFieldFocused = $0 }
                    )
                    .padding(.horizontal, 8)
                }
                .frame(maxWidth: .infinity, minHeight: 34)
                .overlay(Rectangle().stroke(Color.bBorder, lineWidth: 1))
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
                    .background(Color.bInputBg)
                    .overlay(
                        Rectangle()
                            .stroke(Color.bBorder, lineWidth: 1)
                            .padding(.top, -1)
                    )
                }
            }

            // ── Description ───────────────────────────────────────
            ZStack(alignment: .leading) {
                Color.bInputBg
                KeyboardAwareTextField(
                    text: $description,
                    placeholder: "What are you working on?",
                    isFlat: true,
                    autoFocus: false,
                    onTabKey:  startIfValid,
                    onSubmit:  startIfValid
                )
                .padding(.horizontal, 8)
                .focused($descriptionFocused)
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .overlay(Rectangle().stroke(Color.bBorder, lineWidth: 1))

            // ── Start button ──────────────────────────────────────
            Button(action: startIfValid) {
                ZStack {
                    Rectangle().fill(canStart ? Color.white : Color(white: 0.30))
                    Text("START")
                        .font(.system(size: 14, weight: .regular, design: .monospaced))
                        .foregroundColor(canStart ? .black : Color(white: 0.55))
                }
                .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.plain)
            .disabled(!canStart)
            .keyboardShortcut(.return, modifiers: [.command])
        }
        .onAppear {
            calendarManager.refreshCurrentMonthProjects()
            projectFieldFocused = true
        }
    }

    // MARK: - Row

    private func rowButton(_ name: String, highlighted: Bool) -> some View {
        Button(action: { select(name) }) {
            HStack {
                Text(name)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(highlighted ? .black : .white)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(highlighted ? Color.white : Color.clear)
            .contentShape(Rectangle())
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
