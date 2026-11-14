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

}

struct ProjectSummary {
    let projectName: String
    let totalDuration: TimeInterval
    let totalRoundedDuration: TimeInterval
    var hourlyRate: Double? = nil
    var entries: [TimeEntry] = []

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

}

struct MonthSummary {
    let monthStart: Date
    let weekBlocks: [WeekBlock]

    var totalDuration: TimeInterval     { weekBlocks.reduce(0) { $0 + $1.totalDuration } }
    var totalRoundedDuration: TimeInterval { weekBlocks.reduce(0) { $0 + $1.totalRoundedDuration } }
    var hasBreaks: Bool { weekBlocks.contains { $0.hasBreaks } }

    var totalBilledAmount: Double? {
        let amounts = weekBlocks.compactMap { $0.totalBilledAmount }
        return amounts.isEmpty ? nil : amounts.reduce(0, +)
    }

    var formattedTotalRounded: String { totalRoundedDuration.formattedHourMinutes() }

    var currentWeek: WeekBlock? { weekBlocks.first(where: { $0.isCurrentWeek }) }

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

// MARK: - Session Mode & Personal Todos

/// Which side of Tend a session belongs to. Work sessions feed billing; personal
/// sessions are tracked as time slots with no rate attached.
enum SessionMode: String, Codable {
    case work
    case personal

    var label: String { self == .work ? "WORK" : "PERSONAL" }
}

/// A personal todo is an ordinary event in the personal calendar. A timed event
/// is also its planned slot; an all-day event is unscheduled.
struct PersonalTodo: Identifiable {
    let id: String
    let title: String
    let startDate: Date?
    let endDate: Date?

    var slotLabel: String? {
        guard let start = startDate, let end = endDate else { return nil }
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return "\(fmt.string(from: start))–\(fmt.string(from: end))"
    }
}

/// The todo list, persisted as one JSON event per month — the same shape as the
/// project config, instead of one calendar event per todo.
struct PersonalTodoList: Codable {
    struct Item: Codable {
        var id: String
        var title: String
        var slotStart: Date?
        var slotEnd: Date?
    }

    var version: Int = 1
    var todos: [Item] = []
}

/// A personal session that just ended. The popover asks whether its todo is done
/// so it can be removed from the calendar.
struct TodoCompletion {
    let id: String
    let title: String
}
