//
//  ProjectManagerView.swift
//  Tend
//
//  Project settings, shown inside the popover (not a window). The list is the
//  current config; saving writes this month's TEND_CONFIG event.
//

import SwiftUI

struct ProjectSettingsPage: View {
    @ObservedObject var calendarManager: CalendarManager
    let backupManager: BackupManager?
    let onBack: () -> Void

    @State private var projects: [ProjectDefinition] = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var status: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("PROJECTS")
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
            } else if projects.isEmpty {
                Text("No projects.")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(projects.indices, id: \.self) { index in
                            ProjectSettingsRow(
                                project: $projects[index],
                                onDelete: { projects.remove(at: index) }
                            )
                        }
                    }
                }
                .frame(maxHeight: 300)
            }

            HStack(spacing: 10) {
                Button(action: addProject) {
                    Text("+ add")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bText)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)

                Button(action: performBackup) {
                    Text("backup")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
                .buttonStyle(.plain)
                .help("Export all data to CSV in ~/Documents/Tend Backups")

                Spacer()

                if let status {
                    Text(status)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }

                Button(action: save) {
                    Text(isSaving ? "saving…" : "save")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bText)
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        Task {
            let config = await calendarManager.loadMonthConfig(for: Date())
            await MainActor.run {
                projects = config?.projects ?? []
                isLoading = false
            }
        }
    }

    private func addProject() {
        projects.append(ProjectDefinition(name: "", hourlyRate: nil, isActive: true))
    }

    private func save() {
        isSaving = true
        let config = MonthConfig(projects: projects.filter {
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
        Task {
            await calendarManager.saveMonthConfig(config, for: Date())
            await MainActor.run {
                isSaving = false
                onBack()
            }
        }
    }

    private func performBackup() {
        guard let backup = backupManager else {
            status = "backup unavailable"
            return
        }
        status = "backing up…"
        Task {
            let ok = await backup.performBackup()
            await MainActor.run { status = ok ? "✓ saved" : "⚠️ failed" }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await MainActor.run { status = nil }
        }
    }
}

// MARK: - Row

private struct ProjectSettingsRow: View {
    @Binding var project: ProjectDefinition
    let onDelete: () -> Void

    @State private var rateText = ""

    var body: some View {
        HStack(spacing: 6) {
            Toggle("", isOn: $project.isActive)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .controlSize(.small)

            ZStack(alignment: .leading) {
                Color.bInputBg
                KeyboardAwareTextField(
                    text: $project.name,
                    placeholder: "Project",
                    isFlat: true,
                    autoFocus: false
                )
                .padding(.horizontal, 6)
            }
            .frame(height: 26)
            .overlay(Rectangle().stroke(Color.bBorder, lineWidth: 1))

            ZStack(alignment: .leading) {
                Color.bInputBg
                KeyboardAwareTextField(
                    text: $rateText,
                    placeholder: "rate",
                    isFlat: true,
                    autoFocus: false
                )
                .padding(.horizontal, 6)
            }
            .frame(width: 62, height: 26)
            .overlay(Rectangle().stroke(Color.bBorder, lineWidth: 1))

            Button(action: onDelete) {
                Text("−")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(.bTextDim)
            }
            .buttonStyle(.plain)
        }
        .onAppear {
            if let rate = project.hourlyRate {
                rateText = rate.truncatingRemainder(dividingBy: 1) == 0
                    ? String(format: "%.0f", rate)
                    : String(rate)
            }
        }
        .onChange(of: rateText) { _ in
            project.hourlyRate = rateText.isEmpty ? nil : Double(rateText)
        }
    }
}
