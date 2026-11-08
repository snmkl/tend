//
//  DemoCalendarManager.swift
//  TimeTracker
//
//  Synthetic data for demo mode (launch with --demo).
//  No EventKit access is used — all data is generated in-process.
//

import Foundation

// MARK: - Demo Calendar Manager

/// Replaces CalendarManager when the app is launched with --demo.
/// Returns fully synthetic data; never touches EventKit or the user's calendars.
class DemoCalendarManager: CalendarManager {

    // MARK: - Access

    override func requestAccess() async -> Bool { true }

    // Returns false so BackupManager skips — all real EventKit paths are overridden anyway.
    override var hasAccess: Bool { false }

    // MARK: - Published state

    override func refreshTodaysTotal() {
        // 3h 45m of work and a 25m break shown for today
        DispatchQueue.main.async {
            self.todaysTotalTime = (3 * 60 + 45) * 60
            self.todaysBreakTime = 25 * 60
        }
    }

    override func refreshCurrentMonthProjects() {
        DispatchQueue.main.async { self.currentMonthProjects = Self.demoProjects }
    }

    override func prefetchMonthSummary() {
        Task {
            let s = await getMonthSummary()
            await MainActor.run { self.currentMonthSummary = s }
        }
    }

    // MARK: - Data

    override func getMonthSummary(for date: Date? = nil) async -> MonthSummary {
        Self.buildMonthSummary(for: date ?? Date())
    }

    override func getYearSummary(for year: Int) async -> [MonthRevenueSummary] {
        Self.buildYearSummary(for: year)
    }

    // MARK: - Write ops (no-op)

    override func saveEntry(role: CalendarRole, title: String, notes: String, isFree: Bool = false, start: Date, end: Date) {}
    override func saveTimeEntryImmediately(project: String, description: String, start: Date, end: Date) {}
    override func saveBreakEntryImmediately(start: Date, end: Date) {}

    /// Demo must never write to the user's calendars — not even by draining
    /// entries a real session left behind.
    override func flushPendingEntries() {}
    override func loadMonthConfig(for date: Date) async -> MonthConfig? { MonthConfig(projects: Self.demoProjects) }
    override func saveMonthConfig(_ config: MonthConfig, for date: Date) async {}

    // MARK: - Demo projects

    static let demoProjects: [ProjectDefinition] = [
        ProjectDefinition(name: "Acme Corp",     hourlyRate: 120.0),
        ProjectDefinition(name: "Blue Studio",   hourlyRate:  95.0),
        ProjectDefinition(name: "Freelance Web", hourlyRate:  80.0),
    ]

    private static let rateMap: [String: Double] = [
        "Acme Corp":     120.0,
        "Blue Studio":    95.0,
        "Freelance Web":  80.0,
    ]

    // MARK: - Week helper

    private static func mondayOf(_ date: Date) -> Date {
        let cal = Calendar.current
        let weekday = cal.dateComponents([.weekday], from: date).weekday ?? 1
        let daysToMonday = (weekday == 1) ? -6 : (2 - weekday)
        return cal.startOfDay(for: cal.date(byAdding: .day, value: daysToMonday, to: date)!)
    }

    // MARK: - Month summary

    private static func buildMonthSummary(for targetDate: Date) -> MonthSummary {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: targetDate)
        let monthStart      = cal.date(from: comps)!
        let nextMonthStart  = cal.date(byAdding: .month, value: 1, to: monthStart)!
        let firstWeekStart  = mondayOf(monthStart)
        let currentWeekStart = mondayOf(Date())

        var weekBlocks: [WeekBlock] = []
        var weekStart = firstWeekStart
        var pastWeekIndex = 0

        while weekStart <= currentWeekStart && weekStart < nextMonthStart {
            let weekEnd   = cal.date(byAdding: .day, value: 7, to: weekStart)!
            let isCurrent = weekStart == currentWeekStart
            let weekIndex = pastWeekIndex

            let summaries: [ProjectSummary]
            if isCurrent {
                summaries = buildCurrentWeekSummaries(weekStart: weekStart)
            } else {
                summaries = buildPastWeekSummaries(index: weekIndex)
                pastWeekIndex += 1
            }

            if !isCurrent && summaries.isEmpty {
                weekStart = weekEnd
                continue
            }

            weekBlocks.append(WeekBlock(
                weekStart: weekStart,
                weekEnd: weekEnd,
                summaries: summaries,
                isCurrentWeek: isCurrent,
                breakDuration: isCurrent ? 25 * 60 : Self.pastWeekBreakMinutes[weekIndex % Self.pastWeekBreakMinutes.count] * 60
            ))
            weekStart = weekEnd
        }

        return MonthSummary(monthStart: monthStart, weekBlocks: weekBlocks)
    }

    private static let pastWeekBreakMinutes: [Double] = [45, 30, 20, 35]

    // MARK: - Current week entries

    private static func buildCurrentWeekSummaries(weekStart: Date) -> [ProjectSummary] {
        let cal = Calendar.current

        func at(_ dayOffset: Int, _ h: Int, _ m: Int) -> Date {
            let d = cal.date(byAdding: .day, value: dayOffset, to: weekStart)!
            return cal.date(bySettingHour: h, minute: m, second: 0, of: d)!
        }

        func entry(_ proj: String, _ desc: String, _ day: Int, _ h: Int, _ m: Int, _ minutes: Int) -> TimeEntry {
            let start = at(day, h, m)
            let end   = start.addingTimeInterval(TimeInterval(minutes * 60))
            return TimeEntry(project: proj, description: desc, startDate: start, endDate: end)
        }

        // Mon–Fri realistic entries — always shown in full for consistent screenshots
        let rawEntries: [TimeEntry] = [
            entry("Acme Corp",     "Wireframe review",      0,  9,  0, 195),  // Mon 3h15m
            entry("Blue Studio",   "Brand brief analysis",  0, 14,  0, 110),  // Mon 1h50m
            entry("Acme Corp",     "Component development", 1, 10,  0, 225),  // Tue 3h45m
            entry("Blue Studio",   "Logo concepts",         2,  9, 30, 160),  // Wed 2h40m
            entry("Acme Corp",     "Client presentation",   3, 14,  0,  50),  // Thu   50m
            entry("Freelance Web", "Homepage redesign",     4,  9,  0, 130),  // Fri 2h10m
        ]

        var grouped: [String: [TimeEntry]] = [:]
        for e in rawEntries { grouped[e.project, default: []].append(e) }

        return grouped.map { project, entries in
            ProjectSummary(
                projectName: project,
                totalDuration: entries.reduce(0.0) { $0 + $1.duration },
                totalRoundedDuration: entries.reduce(0.0) { $0 + $1.roundedDuration },
                entryCount: entries.count,
                hourlyRate: rateMap[project],
                entries: entries.sorted { $0.startDate < $1.startDate }
            )
        }
        .sorted { $0.totalRoundedDuration > $1.totalRoundedDuration }
    }

    // MARK: - Past week patterns

    private static let pastWeekPatterns: [(acme: Double, blue: Double, freelance: Double)] = [
        (18, 8, 4),
        (20, 10, 0),
        (16, 6, 4),
        (22, 9, 0),
    ]

    private static func buildPastWeekSummaries(index: Int) -> [ProjectSummary] {
        let p = pastWeekPatterns[index % pastWeekPatterns.count]

        func make(_ name: String, hours: Double) -> ProjectSummary? {
            guard hours > 0 else { return nil }
            let rounded = hours * 3600
            return ProjectSummary(
                projectName: name,
                totalDuration: rounded * 0.93,
                totalRoundedDuration: rounded,
                entryCount: max(1, Int(hours / 2.5)),
                hourlyRate: rateMap[name]
            )
        }

        return [
            make("Acme Corp",     hours: p.acme),
            make("Blue Studio",   hours: p.blue),
            make("Freelance Web", hours: p.freelance),
        ].compactMap { $0 }.sorted { $0.totalRoundedDuration > $1.totalRoundedDuration }
    }

    // MARK: - Year summary

    private static func buildYearSummary(for year: Int) -> [MonthRevenueSummary] {
        let cal = Calendar.current
        let today        = Date()
        let currentYear  = cal.component(.year,  from: today)
        let currentMonth = cal.component(.month, from: today)

        // Varied realistic annual pattern (Jan–Dec index 0–11)
        let hourPatterns: [Double] = [140, 118, 152, 128, 144, 162, 155, 148, 132, 156, 140, 98]
        let revPatterns:  [Double] = [15800, 13200, 17100, 14600, 16400, 18200, 17500, 16800, 14900, 17700, 15900, 11200]

        return (1...12).compactMap { month -> MonthRevenueSummary? in
            guard let monthStart = cal.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }

            let isFuture = year > currentYear || (year == currentYear && month > currentMonth)
            if isFuture {
                return MonthRevenueSummary(monthStart: monthStart, totalRoundedDuration: 0, revenue: nil, isFuture: true)
            }

            // Current month: derived from week-level data so charts stay consistent
            if year == currentYear && month == currentMonth {
                let ms = buildMonthSummary(for: today)
                let totalRounded = ms.weekBlocks.reduce(0.0) { $0 + $1.totalRoundedDuration }
                let totalRevenue = ms.weekBlocks.compactMap(\.totalBilledAmount).reduce(0, +)
                return MonthRevenueSummary(
                    monthStart: monthStart,
                    totalRoundedDuration: totalRounded,
                    revenue: totalRevenue > 0 ? totalRevenue : nil,
                    isFuture: false
                )
            }

            let idx = month - 1
            return MonthRevenueSummary(
                monthStart: monthStart,
                totalRoundedDuration: hourPatterns[idx] * 3600,
                revenue: revPatterns[idx],
                isFuture: false
            )
        }
    }
}

// MARK: - Demo Project History Manager

/// Returns pre-populated demo suggestions without touching UserDefaults.
class DemoProjectHistoryManager: ProjectHistoryManager {
    private let demoProjects = ["Acme Corp", "Blue Studio", "Freelance Web"]

    override func getSuggestions(matching query: String) -> [String] {
        let q = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return demoProjects }
        let prefix = demoProjects.filter { $0.lowercased().hasPrefix(q) }
        let substr = demoProjects.filter { !$0.lowercased().hasPrefix(q) && $0.lowercased().contains(q) }
        return prefix + substr
    }

    override func recordProject(_ name: String) {}
}
