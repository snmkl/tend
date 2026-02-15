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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let s = summary {
                monthHeader(s)

                if !s.pastWeeks.isEmpty {
                    Spacer().frame(height: 4)
                    ForEach(s.pastWeeks, id: \.weekStart) { week in
                        pastWeekRow(week)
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
        HStack(alignment: .firstTextBaseline) {
            Text(s.formattedMonth)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundColor(.tendDark.opacity(0.8))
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

    private func pastWeekRow(_ week: WeekBlock) -> some View {
        HStack(spacing: 4) {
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

    private func currentWeekSection(_ week: WeekBlock) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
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
                        HStack(spacing: 4) {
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
            let result = await calendarManager.getMonthSummary()
            await MainActor.run { summary = result }
        }
    }
}
