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
                    Spacer().frame(height: 6)
                    ForEach(s.pastWeeks, id: \.weekStart) { week in
                        pastWeekSection(week)
                    }
                    thinDivider.padding(.vertical, 6)
                }

                if let current = s.currentWeek {
                    currentWeekSection(current)
                }
            }
        }
        .onAppear { load() }
        .onChange(of: calendarManager.todaysTotalTime) { _ in
            if isViewingCurrentMonth { load() }
        }
    }

    // MARK: - Month header

    private func monthHeader(_ s: MonthSummary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Button(action: previousMonth) {
                Image(systemName: "chevron.left")
                    .font(.caption)
                    .foregroundColor(.tendSecondary)
            }
            .buttonStyle(.plain)

            Text(s.formattedMonth)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.tendDark)

            if !isViewingCurrentMonth {
                Button(action: nextMonth) {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.tendSecondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(s.formattedTotalRounded)
                    .font(.system(.subheadline, design: .monospaced))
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

    // MARK: - Past week row

    private func pastWeekSection(_ week: WeekBlock) -> some View {
        let isExpanded = expandedWeeks.contains(week.weekStart)

        return VStack(alignment: .leading, spacing: 2) {
            Button(action: { toggleWeek(week.weekStart) }) {
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8))
                        .foregroundColor(.tendTertiary)
                        .frame(width: 10)
                    Text("W\(week.weekNumber)")
                        .font(.caption)
                        .foregroundColor(.tendTertiary)
                        .frame(minWidth: 20, alignment: .leading)
                    Text(week.formattedDateRange)
                        .font(.caption)
                        .foregroundColor(.tendTertiary)
                    Spacer()
                    Text(week.formattedTotalRounded)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.tendSecondary)
                    billingText(week.totalBilledAmount, size: .caption2)
                }
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)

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

    // MARK: - Past week project row

    private func projectRow(_ proj: ProjectSummary, weekStart: Date) -> some View {
        let projectKey = "\(weekStart.timeIntervalSince1970)-\(proj.projectName)"
        let isExpanded = expandedProjects.contains(projectKey)

        return VStack(alignment: .leading, spacing: 2) {
            Button(action: { toggleProject(projectKey) }) {
                HStack(spacing: 4) {
                    Spacer().frame(width: 18)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8))
                        .foregroundColor(.tendTertiary)
                        .frame(width: 10)
                    Text(proj.projectName)
                        .font(.caption)
                        .foregroundColor(.tendSecondary)
                        .lineLimit(1)
                    Spacer()
                    Text(proj.formattedRoundedDuration)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.tendSecondary)
                    billingText(proj.billedAmount, size: .caption2)
                }
            }
            .buttonStyle(.plain)

            if isExpanded && !proj.entries.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(proj.entries.indices, id: \.self) { idx in
                        taskRow(proj.entries[idx], rate: proj.hourlyRate)
                    }
                }
                .padding(.leading, 28)
            }
        }
    }

    // MARK: - Current week section

    private func currentWeekSection(_ week: WeekBlock) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text("W\(week.weekNumber)")
                    .font(.caption)
                    .foregroundColor(.tendTertiary)
                Text("this week")
                    .font(.caption)
                    .foregroundColor(.tendTertiary)
                Text(week.formattedDateRange)
                    .font(.caption)
                    .foregroundColor(.tendTertiary)
                Spacer()
                Text(week.formattedTotalRounded)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                    .foregroundColor(.tendBrown)
                billingText(week.totalBilledAmount, size: .caption)
            }

            if !week.summaries.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(week.summaries, id: \.projectName) { proj in
                        currentWeekProjectRow(proj, weekStart: week.weekStart)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Current week project row

    private func currentWeekProjectRow(_ proj: ProjectSummary, weekStart: Date) -> some View {
        let projectKey = "\(weekStart.timeIntervalSince1970)-\(proj.projectName)"
        let isExpanded = expandedProjects.contains(projectKey)

        return VStack(alignment: .leading, spacing: 2) {
            Button(action: { toggleProject(projectKey) }) {
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8))
                        .foregroundColor(.tendTertiary)
                        .frame(width: 10)
                    Text(proj.projectName)
                        .font(.callout)
                        .foregroundColor(.tendDark)
                        .lineLimit(1)
                    Spacer()
                    Text(proj.formattedRoundedDuration)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundColor(.tendBrown)
                    billingText(proj.billedAmount, size: .caption)
                }
            }
            .buttonStyle(.plain)

            if isExpanded && !proj.entries.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(proj.entries.indices, id: \.self) { idx in
                        taskRow(proj.entries[idx], rate: proj.hourlyRate)
                    }
                }
                .padding(.leading, 14)
            }
        }
    }

    // MARK: - Task row

    private func taskRow(_ entry: TimeEntry, rate: Double?) -> some View {
        let billedAmount: Double? = {
            guard let r = rate else { return nil }
            return (entry.roundedDuration / 3600.0) * r
        }()

        return HStack(spacing: 4) {
            Text("·")
                .font(.caption)
                .foregroundColor(.tendTertiary)
            Text(entry.description)
                .font(.caption)
                .foregroundColor(.tendSecondary)
                .lineLimit(1)
            Spacer()
            Text(entry.roundedDuration.formattedHourMinutes())
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.tendTertiary)
            if let amount = billedAmount {
                Text(formatEuro(amount))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(.tendGold)
                    .frame(minWidth: 40, alignment: .trailing)
            } else {
                Text("").frame(minWidth: 40)
            }
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func billingText(_ amount: Double?, size: Font) -> some View {
        if let a = amount {
            Text(formatEuro(a))
                .font(size)
                .foregroundColor(.tendGold)
                .frame(minWidth: 40, alignment: .trailing)
        } else {
            Text("").frame(minWidth: 40)
        }
    }

    private var thinDivider: some View {
        Rectangle()
            .fill(Color.tendTertiary.opacity(0.35))
            .frame(height: 1)
    }

    private func formatEuro(_ amount: Double) -> String {
        amount.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "€%.0f", amount)
            : String(format: "€%.2f", amount)
    }

    private func toggleWeek(_ weekStart: Date) {
        if expandedWeeks.contains(weekStart) {
            expandedWeeks.remove(weekStart)
        } else {
            expandedWeeks.insert(weekStart)
        }
    }

    private func toggleProject(_ projectKey: String) {
        if expandedProjects.contains(projectKey) {
            expandedProjects.remove(projectKey)
        } else {
            expandedProjects.insert(projectKey)
        }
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
        if Calendar.current.isDate(newMonth, equalTo: Date(), toGranularity: .month) || newMonth < Date() {
            viewingMonth = newMonth
            expandedWeeks.removeAll()
            expandedProjects.removeAll()
            load()
        }
    }
}
