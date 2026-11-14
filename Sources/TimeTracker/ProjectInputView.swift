//
//  ProjectInputView.swift
//  TimeTracker
//
//  Project selector: one button per project, selected by click or number key,
//  then description and start. Falls back to project history when no projects
//  are configured for the month.
//

import SwiftUI

struct ProjectInputView: View {
    @State private var selectedProject: String?
    @State private var description = ""
    @State private var typedNumber = ""
    @State private var pendingSelect: DispatchWorkItem?
    @FocusState private var descriptionFocused: Bool
    @StateObject private var keys = KeyMonitor()

    @ObservedObject var calendarManager: CalendarManager
    let onStartTracking: (String, String) -> Void
    let onBack: () -> Void

    /// The configured, active projects — the config is the only source, so a
    /// removed project cannot come back through history.
    private var projects: [String] { calendarManager.knownProjects }

    /// A definite height keeps the scroll view from collapsing; past ~6 projects
    /// the list scrolls instead of pushing the rest of the popover down.
    private var listHeight: CGFloat {
        min(CGFloat(projects.count) * 34 + 4, 220)
    }

    private var canStart: Bool {
        selectedProject != nil &&
        !description.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {

            // ── Project buttons ───────────────────────────────────
            if projects.isEmpty {
                Text("No projects yet.")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(Array(projects.enumerated()), id: \.offset) { idx, name in
                            projectButton(name, number: idx + 1,
                                          selected: name == selectedProject)
                        }
                    }
                }
                .frame(height: listHeight)

                if selectedProject == nil, !typedNumber.isEmpty {
                    Text("project \(typedNumber)…")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
            }

            // ── Description + start, once a project is picked ─────
            if let project = selectedProject {
                Text(project.uppercased())
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.bTextDim)
                    .lineLimit(1)

                ZStack(alignment: .leading) {
                    Color.bInputBg
                    KeyboardAwareTextField(
                        text: $description,
                        placeholder: "What are you working on?",
                        isFlat: true,
                        autoFocus: true,
                        onTabKey:  startIfValid,
                        onSubmit:  startIfValid
                    )
                    .padding(.horizontal, 8)
                    .focused($descriptionFocused)
                }
                .frame(maxWidth: .infinity, minHeight: 34)
                .overlay(Rectangle().stroke(Color.bBorder, lineWidth: 1))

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
        }
        .onAppear {
            calendarManager.refreshCurrentMonthProjects()
            keys.onKey = handleKey
            keys.start()
        }
        .onDisappear {
            keys.stop()
            pendingSelect?.cancel()
        }
    }

    // MARK: - Button

    private func projectButton(_ name: String, number: Int, selected: Bool) -> some View {
        Button(action: { select(name) }) {
            HStack(spacing: 8) {
                Text("\(number)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(selected ? .black : .bTextDim)
                    .frame(width: 14, alignment: .trailing)

                Text(name)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(selected ? .black : .bText)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(selected ? Color.white : Color.bInputBg)
            .contentShape(Rectangle())
            .overlay(Rectangle().stroke(selected ? Color.white : Color.bBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Selection

    /// A bare digit picks that project and jumps to the description — no Return.
    /// Past nine projects the digits accumulate into a number, so every project
    /// stays reachable from the keyboard.
    private func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {                      // Esc: clear, then back home
            if selectedProject != nil { selectedProject = nil } else { onBack() }
            return true
        }

        // While the description is being typed, digits belong to the text
        if descriptionFocused { return false }

        guard let value = KeyMonitor.digitValue(event), !projects.isEmpty else { return false }

        if projects.count <= 9 {
            guard value <= projects.count else { return false }
            select(projects[value - 1])
            return true
        }

        typedNumber += String(value)
        let number = Int(typedNumber) ?? 0

        // A bad prefix restarts from this digit alone
        guard number >= 1, number <= projects.count else {
            typedNumber = String(value)
            schedulePendingSelect()
            return true
        }

        // Nothing can extend it further, so there is no reason to wait
        if number * 10 > projects.count {
            select(projects[number - 1])
        } else {
            schedulePendingSelect()
        }
        return true
    }

    /// Waits briefly for another digit before committing the typed number.
    private func schedulePendingSelect() {
        pendingSelect?.cancel()
        let work = DispatchWorkItem {
            let number = Int(typedNumber) ?? 0
            if number >= 1, number <= projects.count {
                select(projects[number - 1])
            }
            typedNumber = ""
        }
        pendingSelect = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func select(_ name: String) {
        pendingSelect?.cancel()
        typedNumber = ""
        selectedProject = name
        DispatchQueue.main.async { descriptionFocused = true }
    }

    // MARK: - Submit

    private func startIfValid() {
        guard let project = selectedProject else { return }
        let desc = description.trimmingCharacters(in: .whitespaces)
        guard !desc.isEmpty else { return }
        onStartTracking(project, desc)
        selectedProject = nil
        description = ""
    }
}
