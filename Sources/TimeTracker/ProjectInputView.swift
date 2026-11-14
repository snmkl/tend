//
//  ProjectInputView.swift
//  TimeTracker
//
//  Project picker: eight projects per page, chosen by number, then a description
//  and start. `9` pages forward, `0` back.
//

import SwiftUI

struct ProjectInputView: View {
    @State private var selectedProject: String?
    @State private var description = ""
    @State private var page = 0
    @FocusState private var descriptionFocused: Bool
    @StateObject private var keys = KeyMonitor()

    @ObservedObject var calendarManager: CalendarManager
    let onStartTracking: (String, String) -> Void
    let onBack: () -> Void

    private static let pageSize = 8

    /// The configured, active projects — the config is the only source, so a
    /// removed project cannot come back through history.
    private var projects: [String] { calendarManager.knownProjects }

    private var pageCount: Int {
        max(1, (projects.count + Self.pageSize - 1) / Self.pageSize)
    }

    private var currentPage: Int { min(page, pageCount - 1) }

    private var pageProjects: [String] {
        Array(projects.dropFirst(currentPage * Self.pageSize).prefix(Self.pageSize))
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
                VStack(spacing: 4) {
                    ForEach(pageProjects.indices, id: \.self) { idx in
                        projectButton(pageProjects[idx], number: idx + 1,
                                      selected: pageProjects[idx] == selectedProject)
                    }
                }

                if pageCount > 1 {
                    pager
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
        .onDisappear { keys.stop() }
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

    // MARK: - Keys

    private func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {                      // Esc: clear, then back home
            if selectedProject != nil { selectedProject = nil } else { onBack() }
            return true
        }

        // While the description is being typed, digits belong to the text
        if descriptionFocused { return false }

        guard let number = KeyMonitor.number(event), !projects.isEmpty else { return false }

        switch number {
        case 9:
            changePage(by: 1)
            return true
        case 0:
            changePage(by: -1)
            return true
        case 1...Self.pageSize:
            guard number <= pageProjects.count else { return false }
            select(pageProjects[number - 1])
            return true
        default:
            return false
        }
    }

    private func changePage(by delta: Int) {
        guard pageCount > 1 else { return }
        page = ((currentPage + delta) % pageCount + pageCount) % pageCount
        selectedProject = nil
    }

    private func select(_ name: String) {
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
