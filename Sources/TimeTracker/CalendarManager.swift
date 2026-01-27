//
//  CalendarManager.swift
//  TimeTracker
//
//  Handles all calendar operations using EventKit.
//
//  IMPORTANT: All time entries are saved to a DEDICATED calendar
//  named "Time Tracker" - separate from your other calendars.
//  This calendar is automatically created on first use.
//

import EventKit
import AppKit
import Combine

class CalendarManager: ObservableObject {
    private let eventStore = EKEventStore()

    @Published private(set) var todaysTotalTime: TimeInterval = 0

    init() {
        refreshTodaysTotal()
    }
    
    // =========================================================
    // CALENDAR CONFIGURATION
    // =========================================================
    // All time entries go to this dedicated calendar.
    // Change this name if you want a different calendar name.
    private let calendarName = "Tend"
    private let calendarColor = NSColor(red: 0.42, green: 0.37, blue: 0.31, alpha: 1.0)  // Muted brown
    // =========================================================
    
    // MARK: - Access Request
    
    /// Requests full access to calendar events.
    /// Returns true if access was granted.
    func requestAccess() async -> Bool {
        do {
            // macOS 14+ API
            if #available(macOS 14.0, *) {
                return try await eventStore.requestFullAccessToEvents()
            } else {
                // Fallback for macOS 13
                return await withCheckedContinuation { continuation in
                    eventStore.requestAccess(to: .event) { granted, _ in
                        continuation.resume(returning: granted)
                    }
                }
            }
        } catch {
            print("❌ Failed to request calendar access: \(error)")
            return false
        }
    }
    
    /// Checks if we currently have calendar access
    var hasAccess: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            return status == .fullAccess
        } else {
            return status == .authorized
        }
    }
    
    // MARK: - Calendar Management
    
    /// Gets the existing "Time Tracker" calendar or creates a new one.
    /// This ensures all time entries go to a DEDICATED calendar,
    /// separate from your personal/work calendars.
    private func getOrCreateCalendar() -> EKCalendar? {
        // First, try to find existing calendar with our name
        let existingCalendars = eventStore.calendars(for: .event)
        if let existing = existingCalendars.first(where: { $0.title == calendarName }) {
            print("✓ Using existing calendar: \(calendarName)")
            return existing
        }
        
        // Create new dedicated calendar
        let calendar = EKCalendar(for: .event, eventStore: eventStore)
        calendar.title = calendarName
        calendar.cgColor = calendarColor.cgColor
        
        // Find a suitable source for the calendar
        // Priority: iCloud > other CalDAV > Local
        guard let source = findBestSource() else {
            print("❌ No suitable calendar source found")
            return nil
        }
        
        calendar.source = source
        
        do {
            try eventStore.saveCalendar(calendar, commit: true)
            print("✓ Created new calendar: \(calendarName) (source: \(source.title))")
            return calendar
        } catch {
            print("❌ Failed to create calendar: \(error)")
            return nil
        }
    }
    
    /// Finds the best available calendar source.
    /// Prefers iCloud for cross-device sync.
    private func findBestSource() -> EKSource? {
        let sources = eventStore.sources
        
        // 1. Prefer iCloud (for sync across devices)
        if let iCloud = sources.first(where: { 
            $0.sourceType == .calDAV && $0.title.lowercased().contains("icloud") 
        }) {
            return iCloud
        }
        
        // 2. Any CalDAV source (Google, Exchange, etc.)
        if let calDAV = sources.first(where: { $0.sourceType == .calDAV }) {
            return calDAV
        }
        
        // 3. Local calendar storage
        if let local = sources.first(where: { $0.sourceType == .local }) {
            return local
        }
        
        // 4. Last resort: any source that can hold event calendars
        return sources.first { source in
            source.calendars(for: .event).count > 0 || source.sourceType == .local
        }
    }
    
    // MARK: - Saving Time Entries

    /// Saves a completed time tracking session as a calendar event.
    /// The event is saved to the dedicated "Tend" calendar.
    func saveTimeEntry(project: String, description: String, start: Date, end: Date) {
        guard hasAccess else {
            print("❌ No calendar access - cannot save time entry")
            showNoAccessNotification()
            return
        }

        guard let calendar = getOrCreateCalendar() else {
            print("❌ Could not get or create calendar")
            return
        }

        // Create the calendar event
        let event = EKEvent(eventStore: eventStore)
        event.title = "\(project) - \(description)"
        event.startDate = start
        event.endDate = end
        event.calendar = calendar  // Explicitly set to our dedicated calendar

        // Add structured notes for reliable parsing
        let duration = end.timeIntervalSince(start)
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        let seconds = Int(duration) % 60
        event.notes = """
            Project: \(project)
            Description: \(description)
            Duration: \(hours)h \(minutes)m \(seconds)s
            Tracked with Tend
            """

        do {
            try eventStore.save(event, span: .thisEvent)
            print("✓ Saved: \"\(project) - \(description)\" (\(hours)h \(minutes)m) to \(calendarName)")
        } catch {
            print("❌ Failed to save event: \(error)")
        }
    }
    
    // MARK: - Notifications
    
    private func showNoAccessNotification() {
        let notification = NSUserNotification()
        notification.title = "Tend"
        notification.informativeText = "Calendar access required to save time entries"
        NSUserNotificationCenter.default.deliver(notification)
    }
    
    // MARK: - Entry Parsing (Backward Compatibility)

    /// Parses a calendar event into a TimeEntry, handling both new and legacy formats.
    /// New format: notes contain "Project:" line
    /// Legacy format: title is "Project - Description"
    private func parseTimeEntry(from event: EKEvent) -> TimeEntry {

        // Try to parse new structured format from notes
        if let notes = event.notes, notes.contains("Project:") {
            let lines = notes.split(separator: "\n", omittingEmptySubsequences: true)
            var project = ""
            var description = ""

            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("Project:") {
                    project = String(trimmed.dropFirst("Project:".count)).trimmingCharacters(in: .whitespaces)
                } else if trimmed.hasPrefix("Description:") {
                    description = String(trimmed.dropFirst("Description:".count)).trimmingCharacters(in: .whitespaces)
                }
            }

            if !project.isEmpty {
                return TimeEntry(
                    project: project,
                    description: description.isEmpty ? "(no description)" : description,
                    startDate: event.startDate,
                    endDate: event.endDate
                )
            }
        }

        // Fall back to parsing legacy format from title ("Project - Description")
        let title = event.title ?? ""
        let parts = title.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) }

        let project = !parts.isEmpty && !parts[0].isEmpty ? parts[0] : "Uncategorized"
        let description = parts.count > 1 && !parts[1].isEmpty ? parts[1] : "(no description)"

        return TimeEntry(
            project: project,
            description: description,
            startDate: event.startDate,
            endDate: event.endDate
        )
    }

    // MARK: - Utilities

    /// Fetches today's tracked entries (for potential future use)
    func getTodaysEntries() -> [EKEvent] {
        guard hasAccess else { return [] }

        // Find our calendar
        guard let calendar = eventStore.calendars(for: .event)
                .first(where: { $0.title == calendarName }) else {
            return []
        }

        let startOfDay = Calendar.current.startOfDay(for: Date())
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay)!

        let predicate = eventStore.predicateForEvents(
            withStart: startOfDay,
            end: endOfDay,
            calendars: [calendar]
        )

        return eventStore.events(matching: predicate)
    }

    /// Returns the total time tracked today
    func getTodaysTotalTime() -> TimeInterval {
        let entries = getTodaysEntries()
        return entries.reduce(0) { total, event in
            total + event.endDate.timeIntervalSince(event.startDate)
        }
    }

    /// Refreshes the published todaysTotalTime property
    func refreshTodaysTotal() {
        let entries = getTodaysEntries()
        todaysTotalTime = entries.reduce(0) { total, event in
            total + event.endDate.timeIntervalSince(event.startDate)
        }
    }

    /// Calculates Monday-Sunday boundaries for the current week
    private func getCurrentWeekBoundaries() -> (start: Date, end: Date) {
        let calendar = Calendar.current
        let today = Date()

        let weekday = calendar.dateComponents([.weekday], from: today).weekday ?? 1
        let daysToMonday = (weekday == 1) ? -6 : (2 - weekday)
        let monday = calendar.date(byAdding: .day, value: daysToMonday, to: today)!

        let weekStart = calendar.startOfDay(for: monday)
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart)!

        return (weekStart, weekEnd)
    }

    /// Fetches entries for the current week (Monday to Sunday)
    func getWeeksEntries() -> [TimeEntry] {
        guard hasAccess else { return [] }

        guard let calendar = eventStore.calendars(for: .event)
                .first(where: { $0.title == calendarName }) else {
            return []
        }

        let (weekStart, weekEnd) = getCurrentWeekBoundaries()
        let predicate = eventStore.predicateForEvents(
            withStart: weekStart,
            end: weekEnd,
            calendars: [calendar]
        )

        return eventStore.events(matching: predicate).map { parseTimeEntry(from: $0) }
    }

    /// Returns a weekly summary aggregating time by project
    func getWeeklySummary() -> WeeklySummary {
        let entries = getWeeksEntries()
        let (weekStart, weekEnd) = getCurrentWeekBoundaries()

        // Group by project, tracking both actual and rounded durations
        var projectMap: [String: (totalActual: TimeInterval, totalRounded: TimeInterval, count: Int)] = [:]

        for entry in entries {
            let key = entry.project
            if var existing = projectMap[key] {
                existing.totalActual += entry.duration
                existing.totalRounded += entry.roundedDuration
                existing.count += 1
                projectMap[key] = existing
            } else {
                projectMap[key] = (entry.duration, entry.roundedDuration, 1)
            }
        }

        // Convert to ProjectSummary array, sorted by rounded duration
        let summaries = projectMap
            .map { ProjectSummary(projectName: $0.key, totalDuration: $0.value.totalActual, totalRoundedDuration: $0.value.totalRounded, entryCount: $0.value.count) }
            .sorted { $0.totalRoundedDuration > $1.totalRoundedDuration }

        return WeeklySummary(weekStart: weekStart, weekEnd: weekEnd, summaries: summaries)
    }
}
