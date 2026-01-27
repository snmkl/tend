//
//  WeeklySummaryView.swift
//  TimeTracker
//
//  Displays weekly time tracking summary grouped by project.
//

import SwiftUI

struct WeeklySummaryView: View {
    @ObservedObject var calendarManager: CalendarManager

    @State private var weeklySummary: WeeklySummary?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let summary = weeklySummary {
                HStack(spacing: 6) {
                    Text("This Week")
                        .font(.caption)
                        .foregroundColor(.tendDark.opacity(0.7))

                    Text(summary.formattedWeekRange)
                        .font(.caption2)
                        .foregroundColor(.tendDark.opacity(0.6))

                    Spacer()

                    VStack(alignment: .trailing, spacing: 0) {
                        Text(summary.formattedRoundedWeekTotal)
                            .font(.system(.body, design: .monospaced))
                            .fontWeight(.semibold)
                            .foregroundColor(.tendBrown)

                        Text(summary.formattedWeekTotal)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.tendDark.opacity(0.5))
                    }
                }

                if !summary.summaries.isEmpty {
                    DisclosureGroup(isExpanded: .constant(true)) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(summary.summaries, id: \.projectName) { projectSummary in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(projectSummary.projectName)
                                            .font(.caption)
                                            .fontWeight(.medium)
                                            .foregroundColor(.tendDark)
                                            .lineLimit(1)

                                        Text("\(projectSummary.entryCount)")
                                            .font(.caption2)
                                            .foregroundColor(.tendDark.opacity(0.6))
                                    }

                                    Spacer()

                                    VStack(alignment: .trailing, spacing: 0) {
                                        Text(projectSummary.formattedRoundedDuration)
                                            .font(.system(.caption, design: .monospaced))
                                            .fontWeight(.semibold)
                                            .foregroundColor(.tendBrown)

                                        Text(projectSummary.formattedDuration)
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundColor(.tendDark.opacity(0.5))
                                    }
                                }
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        EmptyView()
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.5))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.tendBrown.opacity(0.1), lineWidth: 1)
        )
        .onAppear {
            loadWeeklySummary()
        }
    }

    private func loadWeeklySummary() {
        weeklySummary = calendarManager.getWeeklySummary()
    }
}

