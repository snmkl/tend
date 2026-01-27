//
//  Models.swift
//  TimeTracker
//
//  Data models for time tracking entries with project organization.
//

import Foundation

// MARK: - Formatting Utilities

private extension TimeInterval {
    func formattedHourMinutes() -> String {
        let totalMinutes = Int(self) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    func formattedHourMinuteSeconds() -> String {
        let totalSeconds = Int(self)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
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

    var formattedDuration: String {
        totalDuration.formattedHourMinutes()
    }

    var formattedRoundedDuration: String {
        totalRoundedDuration.formattedHourMinutes()
    }
}

struct WeeklySummary {
    let weekStart: Date
    let weekEnd: Date
    let summaries: [ProjectSummary]

    var totalDuration: TimeInterval {
        summaries.reduce(0) { $0 + $1.totalDuration }
    }

    var totalRoundedDuration: TimeInterval {
        summaries.reduce(0) { $0 + $1.totalRoundedDuration }
    }

    var totalEntries: Int {
        summaries.reduce(0) { $0 + $1.entryCount }
    }

    var formattedWeekRange: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: weekStart)) – \(formatter.string(from: weekEnd))"
    }

    var formattedWeekTotal: String {
        totalDuration.formattedHourMinutes()
    }

    var formattedRoundedWeekTotal: String {
        totalRoundedDuration.formattedHourMinutes()
    }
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
