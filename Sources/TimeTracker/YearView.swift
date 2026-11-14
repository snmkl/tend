//
//  YearView.swift
//  TimeTracker
//
//  Annual bar chart: monthly revenue (or hours if billing not configured) + YTD stats.
//

import SwiftUI

struct YearView: View {
    @ObservedObject var calendarManager: CalendarManager
    @State private var months: [MonthRevenueSummary] = []
    @State private var viewingYear: Int = Calendar.current.component(.year, from: Date())
    @StateObject private var keys = KeyMonitor()

    private var currentYear:  Int { Calendar.current.component(.year,  from: Date()) }
    private var currentMonth: Int { Calendar.current.component(.month, from: Date()) }

    // True when at least one month has billing data — switches chart to revenue mode.
    private var hasRevenueData: Bool { months.contains { $0.revenue != nil } }

    private var ytdRevenue: Double { months.compactMap(\.revenue).reduce(0, +) }
    private var ytdHours:   TimeInterval { months.filter { !$0.isFuture }.reduce(0) { $0 + $1.totalRoundedDuration } }

    private var maxBarValue: Double {
        if hasRevenueData {
            return months.compactMap(\.revenue).max() ?? 1
        } else {
            return months.filter { !$0.isFuture }.map(\.totalRoundedDuration).max() ?? 1
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            yearHeader
            Spacer().frame(height: 10)
            barChart
            Spacer().frame(height: 10)
            statsRow
        }
        .onAppear {
            load()
            keys.onKey = { event in
                switch event.keyCode {
                case 123: previousYear(); return true
                case 124: nextYear(); return true
                default:  return false
                }
            }
            keys.start()
        }
        .onDisappear { keys.stop() }
    }

    // MARK: - Year header

    private var yearHeader: some View {
        HStack(spacing: 6) {
            Button(action: previousYear) {
                Text("<")
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(.bText)
            }
            .buttonStyle(.plain)

            Text(String(viewingYear))
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundColor(.bText)

            if viewingYear < currentYear {
                Button(action: nextYear) {
                    Text(">")
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .foregroundColor(.bText)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if hasRevenueData && ytdRevenue > 0 {
                Text(formatEuro(ytdRevenue))
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(.bText)
                Text("YTD")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            }
        }
    }

    // MARK: - Bar chart
    // 12 fixed columns of 27pt each = 324pt (full content width).

    private var barChart: some View {
        let chartH: CGFloat = 80
        let colW:   CGFloat = 27     // 324 / 12 = 27 exactly
        let barW:   CGFloat = 14
        let maxVal  = maxBarValue

        return VStack(spacing: 0) {
            // Bars — two-frame trick: inner sets bar size, outer pins it to column bottom.
            // .clipped() prevents any accidental overflow past the chart area.
            HStack(spacing: 0) {
                ForEach(months.indices, id: \.self) { i in
                    let m = months[i]
                    let value: Double = hasRevenueData ? (m.revenue ?? 0) : m.totalRoundedDuration
                    let barH  = maxVal > 0 ? CGFloat(value / maxVal) * chartH : 0
                    let isNow = !m.isFuture && (i + 1) == currentMonth && viewingYear == currentYear
                    let color: Color = m.isFuture  ? Color(white: 0.18)
                                     : isNow       ? .bText
                                     :               Color(white: 0.50)

                    Rectangle()
                        .fill(color)
                        .frame(width: barW, height: max(0, barH))            // bar dimensions
                        .frame(width: colW, height: chartH, alignment: .bottom) // pin to bottom of column
                        .help(tooltip(m))
                }
            }
            .frame(height: chartH)
            .clipped()

            // Baseline
            Rectangle()
                .fill(Color.bBorder)
                .frame(height: 1)

            Spacer().frame(height: 4)

            // Month labels
            HStack(spacing: 0) {
                ForEach(months.indices, id: \.self) { i in
                    let isNow = (i + 1) == currentMonth && viewingYear == currentYear
                    Text(months[i].shortMonthName)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(isNow ? .bText : .bTextDim)
                        .frame(width: colW)
                }
            }
        }
    }

    // MARK: - Stats row

    private var statsRow: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 1) {
                Text(ytdHours.formattedHourMinutes())
                    .font(.system(size: 15, weight: .regular, design: .monospaced))
                    .foregroundColor(.bText)
                Text("YTD HOURS")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.bTextDim)
            }

            Spacer()

            if hasRevenueData {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(formatEuro(ytdRevenue))
                        .font(.system(size: 15, weight: .regular, design: .monospaced))
                        .foregroundColor(.bText)
                    Text("YTD REVENUE")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
            }
        }
    }

    // MARK: - Helpers

    private func tooltip(_ m: MonthRevenueSummary) -> String {
        guard !m.isFuture else { return "" }
        let fmt = DateFormatter(); fmt.dateFormat = "MMMM"
        let name  = fmt.string(from: m.monthStart)
        let hours = m.totalRoundedDuration.formattedHourMinutes()
        if let rev = m.revenue { return "\(name): \(hours) · \(formatEuro(rev))" }
        return "\(name): \(hours)"
    }

    private func formatEuro(_ amount: Double) -> String {
        amount.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "€%.0f", amount)
            : String(format: "€%.2f", amount)
    }

    private func load() {
        Task {
            let result = await calendarManager.getYearSummary(for: viewingYear)
            await MainActor.run { months = result }
        }
    }

    private func previousYear() {
        viewingYear -= 1
        months = []
        load()
    }

    private func nextYear() {
        guard viewingYear < currentYear else { return }
        viewingYear += 1
        months = []
        load()
    }
}
