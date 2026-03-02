//
//  ProjectManagerView.swift
//  TimeTracker
//
//  In-app editor for project definitions and hourly rates.
//  Config is stored as a TEND_CONFIG event in the Tend calendar.
//

import SwiftUI

struct ProjectManagerView: View {
    @ObservedObject var calendarManager: CalendarManager
    let backupManager: BackupManager?
    @Environment(\.dismiss) var dismiss

    @State private var projects: [ProjectDefinition] = []
    @State private var isSaving = false
    @State private var backupStatus: String? = nil

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text("Projects — \(monthTitle)")
                    .font(.headline)
                    .foregroundColor(.tendDark)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Project list
            if projects.isEmpty {
                VStack {
                    Spacer()
                    Text("No projects yet. Add one below.")
                        .font(.caption)
                        .foregroundColor(.tendDark.opacity(0.5))
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(projects.indices, id: \.self) { index in
                            ProjectRowView(project: $projects[index]) {
                                projects.remove(at: index)
                            }
                            if index < projects.count - 1 {
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                }
            }

            Divider()

            // Footer
            VStack(spacing: 4) {
                if let status = backupStatus {
                    Text(status)
                        .font(.caption2)
                        .foregroundColor(.tendDark.opacity(0.5))
                }

                HStack(spacing: 12) {
                    Button(action: addProject) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                            Text("Add Project")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.tendBrown)

                    Button(action: performBackup) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.doc")
                            Text("Backup")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.tendGold)
                    .help("Export all data to CSV in ~/Documents/Tend Backups")

                    Spacer()

                    Button("Cancel") {
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.tendDark.opacity(0.7))
                    .font(.caption)

                    Button(action: save) {
                        Text(isSaving ? "Saving…" : "Save")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.tendBrown)
                    .controlSize(.small)
                    .disabled(isSaving)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 380, height: 300)
        .background(Color.tendBeige)
        .onAppear {
            loadConfig()
        }
    }

    private func loadConfig() {
        projects = calendarManager.loadMonthConfig(for: Date())?.projects ?? []
    }

    private func addProject() {
        projects.append(ProjectDefinition(name: "", hourlyRate: nil, isActive: true))
    }

    private func save() {
        isSaving = true
        let config = MonthConfig(projects: projects)
        Task {
            await calendarManager.saveMonthConfig(config, for: Date())
            await MainActor.run {
                isSaving = false
                dismiss()
            }
        }
    }

    private func performBackup() {
        guard let backup = backupManager else {
            backupStatus = "Backup unavailable"
            return
        }

        let success = backup.performBackup()
        backupStatus = success ? "✓ Backup saved" : "⚠️ Backup failed"

        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            backupStatus = nil
        }
    }
}

// MARK: - Project Row

private struct ProjectRowView: View {
    @Binding var project: ProjectDefinition
    let onDelete: () -> Void

    @State private var rateText: String = ""

    var body: some View {
        HStack(spacing: 8) {
            Toggle("", isOn: $project.isActive)
                .toggleStyle(.checkbox)
                .labelsHidden()

            TextField("Project name", text: $project.name)
                .textFieldStyle(.plain)
                .foregroundColor(.tendDark)
                .font(.callout)

            Spacer()

            HStack(spacing: 2) {
                TextField("—", text: $rateText)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 52)
                    .foregroundColor(.tendDark.opacity(0.8))
                    .font(.callout)
                Text("/hr")
                    .font(.caption2)
                    .foregroundColor(.tendDark.opacity(0.45))
            }

            Button(action: onDelete) {
                Image(systemName: "minus.circle")
                    .foregroundColor(.tendDark.opacity(0.35))
                    .font(.caption)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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
