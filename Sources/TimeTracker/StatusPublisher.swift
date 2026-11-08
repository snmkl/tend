//
//  StatusPublisher.swift
//  Tend
//
//  Publishes the app's state for external readers — a tmux status line, a shell
//  prompt. Two files, written when something changes and once a second while a
//  session runs so the clock ticks. No IPC, no polling, no helper script:
//
//    status.json  flat, stable keys, for anything that wants the numbers
//    status.txt   the formatted line, for `#(cat ...)` in tmux
//

import Foundation
import Combine

final class StatusPublisher {
    /// Flat and stable: keys are unique so a reader can pull one with a single
    /// pattern match, and the shape never depends on what happens to be running.
    private struct Status: Codable {
        let sessionProject: String?
        let sessionDescription: String?
        let sessionStarted: Int?
        let breakStarted: Int?
        let todayWork: Int
        let todayBreaks: Int
        let weekStart: Int?
        let weekNumber: Int?
        let weekRoundedSeconds: Int?
        let pendingEntries: Int
    }

    private static let directory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Tend")

    static let jsonURL = directory.appendingPathComponent("status.json")
    static let lineURL = directory.appendingPathComponent("status.txt")

    private let timeTracking: TimeTrackingManager
    private let breaks: BreakManager
    private let calendar: CalendarManager
    private var cancellables: Set<AnyCancellable> = []
    private var ticker: Timer?
    private var lastJSON: Data?
    private var lastLine: String?

    init(timeTracking: TimeTrackingManager, breaks: BreakManager, calendar: CalendarManager) {
        self.timeTracking = timeTracking
        self.breaks = breaks
        self.calendar = calendar

        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)

        // Managers publish several properties per change (start sets four), so
        // coalesce before touching the disk.
        timeTracking.objectWillChange
            .merge(with: breaks.objectWillChange, calendar.objectWillChange)
            .debounce(for: .milliseconds(50), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.publish() }
            .store(in: &cancellables)

        publish()
    }

    /// Writes both files. Cheap and synchronous; safe to call right before the
    /// machine sleeps or the app quits.
    func publish() {
        let now = Date()
        updateTicker()

        let status = Status(
            sessionProject: timeTracking.isTracking ? timeTracking.currentProject : nil,
            sessionDescription: timeTracking.isTracking ? timeTracking.currentTaskName : nil,
            sessionStarted: timeTracking.isTracking ? timeTracking.startTime.map(Self.epoch) : nil,
            breakStarted: breaks.isOnBreak ? breaks.startTime.map(Self.epoch) : nil,
            todayWork: Int(calendar.todaysTotalTime),
            todayBreaks: Int(calendar.todaysBreakTime),
            weekStart: calendar.currentMonthSummary?.currentWeek.map { Self.epoch($0.weekStart) },
            weekNumber: calendar.currentMonthSummary?.currentWeek.map { $0.weekNumber },
            weekRoundedSeconds: calendar.currentMonthSummary?.currentWeek.map { Int($0.totalRoundedDuration) },
            pendingEntries: calendar.pendingEntries.count
        )

        if let json = Self.encode(status), json != lastJSON {
            lastJSON = json
            flush(json, to: Self.jsonURL)
        }

        let text = line(now: now)
        if text != lastLine {
            lastLine = text
            flush(Data(text.utf8), to: Self.lineURL)
        }
    }

    // MARK: - Ticking

    /// Rewrite once a second only while something is running: that is the only
    /// time the line changes on its own.
    private func updateTicker() {
        let active = timeTracking.isTracking || breaks.isOnBreak
        if active, ticker != nil { return }

        ticker?.invalidate()
        ticker = nil
        guard active else { return }

        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.publish()
        }
        timer.tolerance = 0.2
        ticker = timer
    }

    // MARK: - The line

    /// `acme 00:42 · 3h25 today · 12h05 W46` — the same shape the menu bar
    /// shows, minus the parts an external reader has nothing to say about.
    private func line(now: Date) -> String {
        var out = ""

        if timeTracking.isTracking, let start = timeTracking.startTime {
            out = "\(timeTracking.currentProject) \(Self.clock(now.timeIntervalSince(start)))"
        }

        if breaks.isOnBreak, let start = breaks.startTime {
            out += (out.isEmpty ? "" : " ") + "break \(Self.clock(now.timeIntervalSince(start)))"
        }

        if !out.isEmpty {
            out += " · "
        }

        out += "\(Self.hours(calendar.todaysTotalTime)) today"

        // Rounded like the weekly view: each entry already rounds up to the
        // nearest half hour, and that is the number the app reports.
        if let week = calendar.currentMonthSummary?.currentWeek {
            out += " · \(Self.hours(week.totalRoundedDuration)) W\(week.weekNumber)"
        }

        let pending = calendar.pendingEntries.count
        if pending > 0 {
            out += " · \(pending) unsaved"
        }

        return out
    }

    /// Matches the menu bar: mm:ss, with hours only once there are any.
    private static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total >= 3600 {
            return String(format: "%02d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
        }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private static func hours(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds + 30) / 60))
        return minutes >= 60 ? String(format: "%dh%02d", minutes / 60, minutes % 60)
                             : "\(minutes)m"
    }

    // MARK: - Plumbing

    private func flush(_ data: Data, to url: URL) {
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            print("❌ Could not write \(url.lastPathComponent): \(error)")
        }
    }

    private static func encode(_ status: Status) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(status)
    }

    private static func epoch(_ date: Date) -> Int {
        Int(date.timeIntervalSince1970)
    }

}
