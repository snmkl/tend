//
//  WeeklySummaryView.swift
//  TimeTracker
//
//  Monthly summary: project × week matrix at a glance, plus current week task detail.
//

import SwiftUI

struct WeeklySummaryView: View {
    @ObservedObject var calendarManager: CalendarManager
    @State private var summary: MonthSummary?
    @State private var expandedProjects: Set<String> = []
    /// `nil` while following the current month, so the view rolls over at a month
    /// boundary instead of freezing on the month it happened to be created in.
    /// A concrete date means the user navigated back to a past month.
    @State private var viewingMonth: Date?
    @StateObject private var keys = KeyMonitor()

    private var isViewingCurrentMonth: Bool {
        guard let viewingMonth else { return true }
        return Calendar.current.isDate(viewingMonth, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let s = summary {
                monthHeader(s)

                if s.weekBlocks.isEmpty {
                    Spacer().frame(height: 8)
                    Text("No entries this month")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.bTextDim)
                } else {
                    Spacer().frame(height: 8)
                    monthMatrix(s)

                    if let current = s.currentWeek {
                        thinDivider.padding(.vertical, 8)
                        currentWeekSection(current)
                    }
                }
            }
        }
        .onAppear {
            if summary == nil, viewingMonth == nil,
               let cached = calendarManager.currentMonthSummary {
                summary = cached
            }
            load()
        }
        .onChange(of: calendarManager.refreshToken) { _ in load() }
        .onAppear {
            keys.onKey = handleKey
            keys.start()
        }
        .onDisappear { keys.stop() }
    }

    /// ←/→ walk months; a number toggles that project in the current week.
    private func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 123: previousMonth(); return true          // ←
        case 124:                                       // →
            guard !isViewingCurrentMonth else { return false }
            nextMonth()
            return true
        default: break
        }

        guard let idx = KeyMonitor.digit(event),
              let week = summary?.currentWeek,
              idx < week.summaries.count else { return false }

        let project = week.summaries[idx]
        toggleProject("\(week.weekStart.timeIntervalSince1970)-\(project.projectName)")
        return true
    }

    // MARK: - Month header

    private func monthHeader(_ s: MonthSummary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Button(action: previousMonth) {
                Text("<")
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(.bText)
            }
            .buttonStyle(.plain)

            Text(s.formattedMonth.uppercased())
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundColor(.bText)

            if !isViewingCurrentMonth {
                Button(action: nextMonth) {
                    Text(">")
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .foregroundColor(.bText)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(s.formattedTotalRounded)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(.bText)
                if let total = s.totalBilledAmount {
                    Text(formatEuro(total))
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
            }
        }
    }

    // MARK: - Month matrix
    //
    // Fixed-width layout: projColW + N × weekCellW = 324pt (content area = 360 - 18×2 padding).
    // This guarantees no overflow regardless of week count.

    private func monthMatrix(_ s: MonthSummary) -> some View {
        let weeks = s.weekBlocks

        var projectTotals: [String: TimeInterval] = [:]
        for week in weeks {
            for proj in week.summaries {
                projectTotals[proj.projectName, default: 0] += proj.totalRoundedDuration
            }
        }
        let projects = projectTotals.keys.sorted { projectTotals[$0]! > projectTotals[$1]! }

        var matrixData: [String: [Date: TimeInterval]] = [:]
        for week in weeks {
            for proj in week.summaries {
                matrixData[proj.projectName, default: [:]][week.weekStart] = proj.totalRoundedDuration
            }
        }

        let hasRevenue = weeks.contains { $0.totalBilledAmount != nil }
        let projColW: CGFloat = 96
        let weekCellW: CGFloat = (324 - projColW) / CGFloat(weeks.count)

        return VStack(alignment: .leading, spacing: 3) {

            // Header: week numbers
            HStack(spacing: 0) {
                Color.clear.frame(width: projColW, height: 1)
                ForEach(weeks, id: \.weekStart) { week in
                    matrixCell(
                        "W\(week.weekNumber)",
                        color: week.isCurrentWeek ? .bText : .bTextDim,
                        isCurrentWeek: week.isCurrentWeek,
                        width: weekCellW
                    )
                }
            }

            thinDivider.padding(.top, 2)

            // Project rows
            ForEach(projects, id: \.self) { project in
                HStack(spacing: 0) {
                    Text(project)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: projColW, alignment: .leading)
                    ForEach(weeks, id: \.weekStart) { week in
                        let dur = matrixData[project]?[week.weekStart]
                        matrixCell(
                            dur.map { $0.formattedHourMinutesCompact() } ?? "—",
                            color: dur != nil
                                ? (week.isCurrentWeek ? .bText : .bTextDim)
                                : Color(white: 0.35),
                            isCurrentWeek: week.isCurrentWeek,
                            width: weekCellW
                        )
                    }
                }
            }

            thinDivider

            // Total hours row
            HStack(spacing: 0) {
                Text("TOTAL")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.bTextDim)
                    .frame(width: projColW, alignment: .leading)
                ForEach(weeks, id: \.weekStart) { week in
                    matrixCell(
                        week.formattedTotalRounded,
                        color: .bText,
                        isCurrentWeek: week.isCurrentWeek,
                        width: weekCellW,
                        weight: .medium
                    )
                }
            }

            // Break row — unbilled, so it sits dimmed below the totals
            if s.hasBreaks {
                HStack(spacing: 0) {
                    Text("BREAK")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bTextDim)
                        .frame(width: projColW, alignment: .leading)
                    ForEach(weeks, id: \.weekStart) { week in
                        matrixCell(
                            week.hasBreaks ? week.formattedBreakDurationCompact : "—",
                            color: week.hasBreaks ? .bTextDim : Color(white: 0.35),
                            isCurrentWeek: week.isCurrentWeek,
                            width: weekCellW
                        )
                    }
                }
            }

            // Revenue row — only rendered when at least one week has billing configured
            if hasRevenue {
                HStack(spacing: 0) {
                    Text("BILLED")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bTextDim)
                        .frame(width: projColW, alignment: .leading)
                    ForEach(weeks, id: \.weekStart) { week in
                        let amt = week.totalBilledAmount
                        matrixCell(
                            amt.map { formatEuro($0) } ?? "—",
                            color: amt != nil ? .bText : Color(white: 0.35),
                            isCurrentWeek: week.isCurrentWeek,
                            width: weekCellW
                        )
                    }
                }
            }
        }
    }

    // Single week column cell: 1pt left separator + right-aligned text.
    // The separator is full-brightness for the current week, dimmed for past weeks.
    private func matrixCell(
        _ text: String,
        color: Color,
        isCurrentWeek: Bool,
        width: CGFloat,
        weight: Font.Weight = .regular
    ) -> some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(isCurrentWeek ? Color.bBorder : Color.bBorder.opacity(0.38))
                .frame(width: 1)
            Text(text)
                .font(.system(size: 11, weight: weight, design: .monospaced))
                .foregroundColor(color)
                .lineLimit(1)
                .frame(width: width - 1, alignment: .trailing)
        }
        .frame(width: width)
    }

    // MARK: - Current week section

    private func currentWeekSection(_ week: WeekBlock) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text("W\(week.weekNumber)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
                Text("THIS WEEK")
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(.bText)
                Spacer()
                if week.hasBreaks {
                    Text("☾ \(week.formattedBreakDuration)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
                Text(week.formattedTotalRounded)
                    .font(.system(size: 15, weight: .regular, design: .monospaced))
                    .foregroundColor(.bText)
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
                    Text(isExpanded ? "[-]" : "[+]")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bTextDim)
                        .lineLimit(1)
                        .fixedSize()
                    Text(proj.projectName)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .foregroundColor(.bText)
                        .lineLimit(1)
                    Spacer()
                    Text(proj.formattedRoundedDuration)
                        .font(.system(size: 14, weight: .regular, design: .monospaced))
                        .foregroundColor(.bText)
                    billingText(proj.billedAmount, size: .caption)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded && !proj.entries.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(proj.entries.indices, id: \.self) { idx in
                        taskRow(proj.entries[idx], rate: proj.hourlyRate)
                    }
                }
                .padding(.leading, 24)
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
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.bTextDim)
            Text(entry.description)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.bTextDim)
                .lineLimit(1)
            Spacer()
            Text(entry.roundedDuration.formattedHourMinutes())
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.bText)
            if let amount = billedAmount {
                Text(formatEuro(amount))
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(.bTextDim)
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
                .monospaced()
                .fontWeight(.regular)
                .foregroundColor(.bTextDim)
                .frame(minWidth: 40, alignment: .trailing)
        } else {
            Text("").frame(minWidth: 40)
        }
    }

    private var thinDivider: some View {
        Rectangle()
            .fill(Color.bBorder)
            .frame(height: 1)
    }

    private func formatEuro(_ amount: Double) -> String {
        amount.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "€%.0f", amount)
            : String(format: "€%.2f", amount)
    }

    private func toggleProject(_ projectKey: String) {
        if expandedProjects.contains(projectKey) {
            expandedProjects.remove(projectKey)
        } else {
            expandedProjects.insert(projectKey)
        }
    }

    private func load() {
        let month = viewingMonth ?? Date()
        Task {
            let result = await calendarManager.getMonthSummary(for: month)
            await MainActor.run { summary = result }
        }
    }

    private func previousMonth() {
        guard let newMonth = Calendar.current.date(byAdding: .month, value: -1, to: viewingMonth ?? Date()) else { return }
        viewingMonth = newMonth
        expandedProjects.removeAll()
        load()
    }

    private func nextMonth() {
        guard let newMonth = Calendar.current.date(byAdding: .month, value: 1, to: viewingMonth ?? Date()) else { return }
        // Landing back on the current month resumes following today, so the view
        // rolls over again at the next month boundary.
        viewingMonth = Calendar.current.isDate(newMonth, equalTo: Date(), toGranularity: .month) ? nil : newMonth
        expandedProjects.removeAll()
        load()
    }
}
