//
//  Models.swift
//  TimeTracker
//
//  Data models for time tracking entries with project organization.
//

import Foundation

// MARK: - Formatting Utilities

extension TimeInterval {
    func formattedHourMinutes() -> String {
        let totalMinutes = Int(self) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    // Compact variant for dense matrix cells: "4h30m", "4h", "30m"
    func formattedHourMinutesCompact() -> String {
        let totalMinutes = Int(self) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 { return "\(hours)h\(minutes)m" }
        return hours > 0 ? "\(hours)h" : "\(minutes)m"
    }

    func formattedHourMinuteSeconds() -> String {
        let totalSeconds = Int(self)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    /// Menu bar format: MM:SS, or HH:MM:SS once past an hour.
    func formattedMenuBarTime() -> String {
        let totalSeconds = Int(self)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }
}

// MARK: - Time Entry Models

struct TimeEntry {
    private static let roundingInterval: TimeInterval = 30 * 60

    let project: String
    let description: String
    let startDate: Date
    let endDate: Date

    var duration: TimeInterval {
        endDate.timeIntervalSince(startDate)
    }

    var roundedDuration: TimeInterval {
        let seconds = Int(duration)
        let roundedSeconds = Int(ceil(Double(seconds) / Double(Self.roundingInterval))) * Int(Self.roundingInterval)
        return TimeInterval(roundedSeconds)
    }

    var formattedDuration: String {
        duration.formattedHourMinuteSeconds()
    }
}

struct ProjectSummary {
    let projectName: String
    let totalDuration: TimeInterval
    let totalRoundedDuration: TimeInterval
    let entryCount: Int
    var hourlyRate: Double? = nil
    var entries: [TimeEntry] = []

    var formattedDuration: String {
        totalDuration.formattedHourMinutes()
    }

    var formattedRoundedDuration: String {
        totalRoundedDuration.formattedHourMinutes()
    }

    var billedAmount: Double? {
        guard let rate = hourlyRate else { return nil }
        return (totalRoundedDuration / 3600.0) * rate
    }
}

struct WeekBlock {
    let weekStart: Date
    let weekEnd: Date   // exclusive (start of next week)
    let summaries: [ProjectSummary]
    let isCurrentWeek: Bool
    /// Unbilled break time recorded that week.
    var breakDuration: TimeInterval = 0

    var hasBreaks: Bool { breakDuration > 0 }
    var formattedBreakDuration: String { breakDuration.formattedHourMinutes() }
    var formattedBreakDurationCompact: String { breakDuration.formattedHourMinutesCompact() }

    var totalDuration: TimeInterval     { summaries.reduce(0) { $0 + $1.totalDuration } }
    var totalRoundedDuration: TimeInterval { summaries.reduce(0) { $0 + $1.totalRoundedDuration } }

    var totalBilledAmount: Double? {
        let amounts = summaries.compactMap { $0.billedAmount }
        return amounts.isEmpty ? nil : amounts.reduce(0, +)
    }

    var formattedTotalRounded: String { totalRoundedDuration.formattedHourMinutes() }

    /// ISO 8601 week number
    var weekNumber: Int {
        Calendar.current.component(.weekOfYear, from: weekStart)
    }

    /// Compact date range, e.g. "Feb 3–9" or "Jan 27–Feb 2"
    var formattedDateRange: String {
        let cal = Calendar.current
        let endInclusive = cal.date(byAdding: .day, value: -1, to: weekEnd)!
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        let startStr = fmt.string(from: weekStart)
        if cal.component(.month, from: weekStart) == cal.component(.month, from: endInclusive) {
            fmt.dateFormat = "d"
            return "\(startStr)–\(fmt.string(from: endInclusive))"
        } else {
            return "\(startStr)–\(fmt.string(from: endInclusive))"
        }
    }
}

struct MonthSummary {
    let monthStart: Date
    let weekBlocks: [WeekBlock]

    var totalDuration: TimeInterval     { weekBlocks.reduce(0) { $0 + $1.totalDuration } }
    var totalRoundedDuration: TimeInterval { weekBlocks.reduce(0) { $0 + $1.totalRoundedDuration } }
    var totalBreakDuration: TimeInterval { weekBlocks.reduce(0) { $0 + $1.breakDuration } }
    var hasBreaks: Bool { weekBlocks.contains { $0.hasBreaks } }

    var totalBilledAmount: Double? {
        let amounts = weekBlocks.compactMap { $0.totalBilledAmount }
        return amounts.isEmpty ? nil : amounts.reduce(0, +)
    }

    var formattedTotalRounded: String { totalRoundedDuration.formattedHourMinutes() }

    var currentWeek: WeekBlock? { weekBlocks.first(where: { $0.isCurrentWeek }) }
    var pastWeeks: [WeekBlock]  { weekBlocks.filter { !$0.isCurrentWeek } }

    var formattedMonth: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM yyyy"
        return fmt.string(from: monthStart)
    }
}

// MARK: - Year Summary Models

struct MonthRevenueSummary {
    let monthStart: Date
    let totalRoundedDuration: TimeInterval
    let revenue: Double?
    let isFuture: Bool

    var shortMonthName: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM"
        return String(fmt.string(from: monthStart).prefix(1))
    }
}

// MARK: - Project Configuration Models

struct ProjectDefinition: Codable, Identifiable {
    var id: String { name }
    var name: String
    var hourlyRate: Double?
    var isActive: Bool

    init(name: String, hourlyRate: Double? = nil, isActive: Bool = true) {
        self.name = name
        self.hourlyRate = hourlyRate
        self.isActive = isActive
    }
}

struct MonthConfig: Codable {
    var version: Int
    var projects: [ProjectDefinition]

    init(projects: [ProjectDefinition] = []) {
        self.version = 1
        self.projects = projects
    }
}

// MARK: - Pending Entries

/// A finished session that could not be written to the calendar yet. EventKit can
/// fail (stale store, revoked access) and the tracked time must not be lost with it.
struct PendingEntry: Codable {
    let role: String
    let title: String
    let notes: String
    let isFree: Bool
    let start: Date
    let end: Date

    var calendarRole: CalendarRole { CalendarRole(rawValue: role) ?? .work }
}

// MARK: - Project History Models

struct ProjectHistoryItem {
    let name: String
    var lastUsed: Date
    var useCount: Int

    mutating func recordUse() {
        lastUsed = Date()
        useCount += 1
    }

    func score() -> Double {
        let recencyWeight: Double = 100000
        return lastUsed.timeIntervalSinceNow * recencyWeight + Double(useCount) * 10
    }
}

class ProjectHistoryManager: ObservableObject {
    private let defaults = UserDefaults.standard
    private let historyKey = "Tend.projectHistory"
    private var history: [String: ProjectHistoryItem] = [:]
    private let maxProjects = 20

    init() {
        loadHistory()
    }

    func recordProject(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if var existing = history[trimmed] {
            existing.recordUse()
            history[trimmed] = existing
        } else {
            history[trimmed] = ProjectHistoryItem(name: trimmed, lastUsed: Date(), useCount: 1)
        }

        if history.count > maxProjects {
            let sorted = history.values.sorted { $0.score() > $1.score() }
            history = Dictionary(uniqueKeysWithValues: sorted.prefix(maxProjects).map { ($0.name, $0) })
        }

        saveHistory()
    }

    func getSuggestions(matching query: String) -> [String] {
        let lowercaseQuery = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        let items = history.values.sorted { $0.score() > $1.score() }

        guard !lowercaseQuery.isEmpty else {
            return items.map { $0.name }
        }

        let prefixMatches = items.filter { $0.name.lowercased().hasPrefix(lowercaseQuery) }
        let substringMatches = items.filter {
            !$0.name.lowercased().hasPrefix(lowercaseQuery) &&
            $0.name.lowercased().contains(lowercaseQuery)
        }

        return (prefixMatches + substringMatches).map { $0.name }
    }

    private func saveHistory() {
        let items = history.values.map { item -> [String: Any] in
            ["name": item.name, "lastUsed": item.lastUsed, "useCount": item.useCount]
        }
        defaults.set(items, forKey: historyKey)
    }

    private func loadHistory() {
        guard let items = defaults.array(forKey: historyKey) as? [[String: Any]] else {
            history = [:]
            return
        }

        history = [:]
        for item in items {
            if let name = item["name"] as? String,
               let lastUsed = item["lastUsed"] as? Date,
               let useCount = item["useCount"] as? Int {
                history[name] = ProjectHistoryItem(name: name, lastUsed: lastUsed, useCount: useCount)
            }
        }
    }
}
