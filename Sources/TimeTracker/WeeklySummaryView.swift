//
//  WeeklySummaryView.swift
//  TimeTracker
//
//  Monthly summary: past weeks (compact rows) + current week (project breakdown).
//

import SwiftUI

struct WeeklySummaryView: View {
    @ObservedObject var calendarManager: CalendarManager
    @State private var summary: MonthSummary?
    @State private var expandedWeeks: Set<Date> = []
    @State private var expandedProjects: Set<String> = [] // Format: "weekStart-projectName"
    @State private var viewingMonth: Date = Date()

    private var isViewingCurrentMonth: Bool {
        let cal = Calendar.current
        return cal.isDate(viewingMonth, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let s = summary {
                monthHeader(s)

                if !s.pastWeeks.isEmpty {
                    Spacer().frame(height: 4)
                    ForEach(s.pastWeeks, id: \.weekStart) { week in
                        pastWeekSection(week)
                    }
                    thinDivider.padding(.vertical, 4)
                }

                if let current = s.currentWeek {
                    currentWeekSection(current)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.5))
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.tendBrown.opacity(0.1), lineWidth: 1))
        .onAppear { load() }
    }

    // MARK: - Sub-views

    private func monthHeader(_ s: MonthSummary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            // Previous month button
            Button(action: previousMonth) {
                Image(systemName: "chevron.left")
                    .font(.caption2)
                    .foregroundColor(.tendDark.opacity(0.5))
            }
            .buttonStyle(.plain)

            Text(s.formattedMonth)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundColor(.tendDark.opacity(0.8))

            // Next month button (only show if not viewing current month)
            if !isViewingCurrentMonth {
                Button(action: nextMonth) {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundColor(.tendDark.opacity(0.5))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(s.formattedTotalRounded)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                    .foregroundColor(.tendBrown)
                if let total = s.totalBilledAmount {
                    Text(formatEuro(total))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.tendGold)
                }
            }
        }
    }

    private func pastWeekSection(_ week: WeekBlock) -> some View {
        let isExpanded = expandedWeeks.contains(week.weekStart)

        return VStack(alignment: .leading, spacing: 2) {
            // Week header row (tappable)
            Button(action: { toggleWeek(week.weekStart) }) {
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundColor(.tendDark.opacity(0.3))
                        .frame(width: 12)
                    Text("W\(week.weekNumber)")
                        .font(.caption)
                        .foregroundColor(.tendDark.opacity(0.35))
                        .frame(minWidth: 20, alignment: .leading)
                    Text(week.formattedDateRange)
                        .font(.caption)
                        .foregroundColor(.tendDark.opacity(0.45))
                    Spacer()
                    Text(week.formattedTotalRounded)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.tendBrown.opacity(0.75))
                    billingText(week.totalBilledAmount)
                }
                .padding(.vertical, 1)
            }
            .buttonStyle(.plain)

            // Project breakdown (when expanded)
            if isExpanded && !week.summaries.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(week.summaries, id: \.projectName) { proj in
                        projectRow(proj, weekStart: week.weekStart)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func projectRow(_ proj: ProjectSummary, weekStart: Date) -> some View {
        let projectKey = "\(weekStart.timeIntervalSince1970)-\(proj.projectName)"
        let isExpanded = expandedProjects.contains(projectKey)

        return VStack(alignment: .leading, spacing: 2) {
            // Project header (tappable)
            Button(action: { toggleProject(projectKey) }) {
                HStack(spacing: 4) {
                    Spacer().frame(width: 32) // Indent
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundColor(.tendDark.opacity(0.25))
                        .frame(width: 10)
                    Text(proj.projectName)
                        .font(.caption)
                        .foregroundColor(.tendDark.opacity(0.6))
                        .lineLimit(1)
                    Spacer()
                    Text(proj.formattedRoundedDuration)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.tendBrown.opacity(0.7))
                    billingText(proj.billedAmount)
                }
            }
            .buttonStyle(.plain)

            // Individual tasks (when expanded)
            if isExpanded && !proj.entries.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(proj.entries.indices, id: \.self) { idx in
                        taskRow(proj.entries[idx], rate: proj.hourlyRate)
                    }
                }
                .padding(.leading, 42)
            }
        }
    }

    private func taskRow(_ entry: TimeEntry, rate: Double?) -> some View {
        let billedAmount: Double? = {
            guard let r = rate else { return nil }
            return (entry.roundedDuration / 3600.0) * r
        }()

        return HStack(spacing: 4) {
            Text("•")
                .font(.caption2)
                .foregroundColor(.tendDark.opacity(0.3))
            Text(entry.description)
                .font(.caption)
                .foregroundColor(.tendDark.opacity(0.5))
                .lineLimit(1)
            Spacer()
            Text(entry.roundedDuration.formattedHourMinutes())
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.tendBrown.opacity(0.6))
            if let amount = billedAmount {
                Text(formatEuro(amount))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(.tendGold.opacity(0.8))
                    .frame(minWidth: 40, alignment: .trailing)
            } else {
                Text("").frame(minWidth: 40)
            }
        }
    }

    private func currentWeekProjectRow(_ proj: ProjectSummary, weekStart: Date) -> some View {
        let projectKey = "\(weekStart.timeIntervalSince1970)-\(proj.projectName)"
        let isExpanded = expandedProjects.contains(projectKey)

        return VStack(alignment: .leading, spacing: 2) {
            // Project header (tappable)
            Button(action: { toggleProject(projectKey) }) {
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundColor(.tendDark.opacity(0.25))
                        .frame(width: 10)
                    Text(proj.projectName)
                        .font(.caption)
                        .foregroundColor(.tendDark.opacity(0.7))
                        .lineLimit(1)
                    Spacer()
                    Text(proj.formattedRoundedDuration)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.tendBrown.opacity(0.8))
                    billingText(proj.billedAmount)
                }
            }
            .buttonStyle(.plain)

            // Individual tasks (when expanded)
            if isExpanded && !proj.entries.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(proj.entries.indices, id: \.self) { idx in
                        taskRow(proj.entries[idx], rate: proj.hourlyRate)
                    }
                }
                .padding(.leading, 10)
            }
        }
    }

    private func toggleProject(_ projectKey: String) {
        if expandedProjects.contains(projectKey) {
            expandedProjects.remove(projectKey)
        } else {
            expandedProjects.insert(projectKey)
        }
    }

    private func toggleWeek(_ weekStart: Date) {
        if expandedWeeks.contains(weekStart) {
            expandedWeeks.remove(weekStart)
        } else {
            expandedWeeks.insert(weekStart)
        }
    }

    private func currentWeekSection(_ week: WeekBlock) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text("W\(week.weekNumber)")
                    .font(.caption)
                    .foregroundColor(.tendDark.opacity(0.3))
                Text("this week")
                    .font(.caption)
                    .foregroundColor(.tendDark.opacity(0.4))
                Text(week.formattedDateRange)
                    .font(.caption)
                    .foregroundColor(.tendDark.opacity(0.35))
                Spacer()
                Text(week.formattedTotalRounded)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.medium)
                    .foregroundColor(.tendBrown)
                billingText(week.totalBilledAmount)
            }

            if !week.summaries.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(week.summaries, id: \.projectName) { proj in
                        currentWeekProjectRow(proj, weekStart: week.weekStart)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    @ViewBuilder
    private func billingText(_ amount: Double?) -> some View {
        if let a = amount {
            Text(formatEuro(a))
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.tendGold)
                .frame(minWidth: 40, alignment: .trailing)
        } else {
            Text("").frame(minWidth: 40)
        }
    }

    private var thinDivider: some View {
        Rectangle()
            .fill(Color.tendBrown.opacity(0.12))
            .frame(height: 1)
    }

    /// Shows decimals only when the amount has a fractional part, e.g. "€75" or "€87.50"
    private func formatEuro(_ amount: Double) -> String {
        amount.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "€%.0f", amount)
            : String(format: "€%.2f", amount)
    }

    private func load() {
        Task {
            let result = await calendarManager.getMonthSummary(for: viewingMonth)
            await MainActor.run { summary = result }
        }
    }

    private func previousMonth() {
        guard let newMonth = Calendar.current.date(byAdding: .month, value: -1, to: viewingMonth) else { return }
        viewingMonth = newMonth
        expandedWeeks.removeAll()
        expandedProjects.removeAll()
        load()
    }

    private func nextMonth() {
        guard let newMonth = Calendar.current.date(byAdding: .month, value: 1, to: viewingMonth) else { return }
        // Don't go beyond current month
        if Calendar.current.isDate(newMonth, equalTo: Date(), toGranularity: .month) ||
           newMonth < Date() {
            viewingMonth = newMonth
            expandedWeeks.removeAll()
            expandedProjects.removeAll()
            load()
        }
    }
}
