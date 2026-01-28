//
//  ProjectInputView.swift
//  TimeTracker
//
//  Two-field input view for project and description with autocomplete.
//

import SwiftUI

struct ProjectInputView: View {
    private static let suggestionsLimit = 5
    private static let focusDelay = 0.1

    @State private var projectName = ""
    @State private var description = ""
    @State private var showSuggestions = false
    @FocusState private var projectFocused: Bool
    @FocusState private var descriptionFocused: Bool

    @ObservedObject var projectHistory: ProjectHistoryManager

    let onStartTracking: (String, String) -> Void

    private var suggestions: [String] {
        Array(projectHistory.getSuggestions(matching: projectName).prefix(Self.suggestionsLimit))
    }

    private var canStart: Bool {
        !projectName.trimmingCharacters(in: .whitespaces).isEmpty &&
            !description.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Project field with suggestions
            VStack(alignment: .leading, spacing: 4) {
                TextField("Project", text: $projectName)
                    .textFieldStyle(.roundedBorder)
                    .foregroundColor(.tendDark)
                    .accentColor(.tendBrown)
                    .focused($projectFocused)
                    .background(Color.white)
                    .onChange(of: projectName) { _ in
                        showSuggestions = projectFocused && !projectName.trimmingCharacters(in: .whitespaces).isEmpty
                    }
                    .onChange(of: descriptionFocused) { focused in
                        if focused && !suggestions.isEmpty {
                            projectName = suggestions[0]
                            showSuggestions = false
                        }
                    }
                    .onSubmit {
                        descriptionFocused = true
                    }

                // Suggestions dropdown
                if showSuggestions && !suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(suggestions.indices, id: \.self) { idx in
                            Button(action: {
                                projectName = suggestions[idx]
                                showSuggestions = false
                                descriptionFocused = true
                            }) {
                                HStack {
                                    Text(suggestions[idx])
                                        .foregroundColor(.tendDark)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                            .background(Color.white.opacity(0.3))

                            if idx < suggestions.count - 1 {
                                Divider()
                                    .padding(.horizontal, 4)
                            }
                        }
                    }
                    .background(Color.white.opacity(0.7))
                    .cornerRadius(6)
                    .padding(.top, 2)
                }
            }

            // Description field
            TextField("What are you working on?", text: $description)
                .textFieldStyle(.roundedBorder)
                .foregroundColor(.tendDark)
                .accentColor(.tendBrown)
                .focused($descriptionFocused)
                .background(Color.white)
                .onSubmit {
                    startIfValid()
                }

            HStack {
                Spacer()
                Button(action: startIfValid) {
                    Text("Start Tracking")
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.tendBrown)
                .controlSize(.regular)
                .disabled(!canStart)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusDelay) {
                projectFocused = true
            }
        }
    }

    private func startIfValid() {
        let project = projectName.trimmingCharacters(in: .whitespaces)
        let desc = description.trimmingCharacters(in: .whitespaces)

        guard !project.isEmpty && !desc.isEmpty else { return }

        onStartTracking(project, desc)
        projectHistory.recordProject(project)

        projectName = ""
        description = ""
    }
}
