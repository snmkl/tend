//
//  DaySummaryView.swift
//  Tend
//
//  Today at a glance: work, personal, and break sessions as time slots.
//

import SwiftUI

struct DaySummaryView: View {
    @ObservedObject var calendarManager: CalendarManager

    @State private var work: [TimeEntry] = []
    @State private var personal: [TimeEntry] = []
    @State private var breaks: [TimeEntry] = []

    private var isEmpty: Bool { work.isEmpty && personal.isEmpty && breaks.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isEmpty {
                Text("Nothing tracked today")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    section("WORK", entries: work, total: calendarManager.todaysTotalTime)
                    section("PERSONAL", entries: personal, total: calendarManager.todaysPersonalTime)
                    section("BREAK", entries: breaks, total: calendarManager.todaysBreakTime)
                }
            }
        }
        .onAppear { load() }
        .onChange(of: calendarManager.refreshToken) { _ in load() }
    }

    // MARK: - Section

    @ViewBuilder
    private func section(_ title: String, entries: [TimeEntry], total: TimeInterval) -> some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title)
                        .font(.system(size: 10, design: .monospaced))
                        .tracking(1)
                        .foregroundColor(.bTextDim)
                    Spacer()
                    Text(total.formattedHourMinutes())
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }

                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    row(entry)
                }
            }
        }
    }

    private func row(_ entry: TimeEntry) -> some View {
        HStack(spacing: 8) {
            Text(slot(entry))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.bTextDim)
                .fixedSize()

            Text(entry.project)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.bText)
                .lineLimit(1)

            if let desc = description(entry) {
                Text("·")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.bTextDim)
                Text(desc)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
    }

    private func slot(_ entry: TimeEntry) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return "\(fmt.string(from: entry.startDate))–\(fmt.string(from: entry.endDate))"
    }

    private func description(_ entry: TimeEntry) -> String? {
        let desc = entry.description
        guard !desc.isEmpty, desc != "(no description)", desc != entry.project else { return nil }
        return desc
    }

    // MARK: - Loading

    private func load() {
        Task {
            let cal = Calendar.current
            let start = cal.startOfDay(for: Date())
            let end = cal.date(byAdding: .day, value: 1, to: start)!
            let w = await calendarManager.entries(role: .work, from: start, to: end)
            let p = await calendarManager.entries(role: .personal, from: start, to: end)
            let b = await calendarManager.entries(role: .breaks, from: start, to: end)
            await MainActor.run {
                work = w.sorted { $0.startDate < $1.startDate }
                personal = p.sorted { $0.startDate < $1.startDate }
                breaks = b.sorted { $0.startDate < $1.startDate }
            }
        }
    }
}
