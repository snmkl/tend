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
    let eventStore = EKEventStore()

    @Published private(set) var todaysTotalTime: TimeInterval = 0
    @Published var currentMonthProjects: [ProjectDefinition] = []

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
            showSaveErrorAlert(message: "Calendar access denied. Please grant access in System Settings > Privacy & Security > Calendars.")
            return
        }

        guard let calendar = getOrCreateCalendar() else {
            print("❌ Could not get or create calendar")
            showSaveErrorAlert(message: "Failed to create or find the Tend calendar. Please check Calendar.app.")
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

            // Verify the event was actually saved
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.verifyEventSaved(eventIdentifier: event.eventIdentifier)
            }
        } catch {
            print("❌ Failed to save event: \(error)")
            showSaveErrorAlert(message: "Failed to save time entry: \(error.localizedDescription)")
        }
    }

    private func verifyEventSaved(eventIdentifier: String?) {
        guard let identifier = eventIdentifier,
              let event = eventStore.event(withIdentifier: identifier) else {
            print("⚠️ Warning: Could not verify event was saved")
            showSaveErrorAlert(message: "Time entry may not have been saved. Please check Calendar.app.")
            return
        }
        print("✓ Verified: Event saved with ID \(identifier)")
    }

    private func showSaveErrorAlert(message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Save Failed"
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
    
    // MARK: - Notifications
    
    private func showNoAccessNotification() {
        let notification = NSUserNotification()
        notification.title = "Tend"
        notification.informativeText = "Calendar access required to save time entries"
        NSUserNotificationCenter.default.deliver(notification)
    }
    
    // MARK: - Calendar Access (for BackupManager)

    /// Returns the Tend calendar if it exists
    func getTendCalendar() -> EKCalendar? {
        return eventStore.calendars(for: .event)
            .first(where: { $0.title == calendarName })
    }

    // MARK: - Entry Parsing (Backward Compatibility)

    /// Parses a calendar event into a TimeEntry, handling both new and legacy formats.
    /// New format: notes contain "Project:" line
    /// Legacy format: title is "Project - Description"
    func parseTimeEntryPublic(from event: EKEvent) -> TimeEntry {
        return parseTimeEntry(from: event)
    }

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

        return eventStore.events(matching: predicate).filter { $0.title != "TEND_CONFIG" }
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

    /// Fetches parsed entries for an arbitrary date range from the Tend calendar.
    private func getEntriesForRange(start: Date, end: Date) -> [TimeEntry] {
        guard hasAccess else { return [] }
        guard let calendar = eventStore.calendars(for: .event)
                .first(where: { $0.title == calendarName }) else { return [] }

        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [calendar])
        return eventStore.events(matching: predicate)
            .filter { $0.title != "TEND_CONFIG" }
            .map { parseTimeEntry(from: $0) }
    }

    /// Fetches entries for the current week (Monday to Sunday)
    func getWeeksEntries() -> [TimeEntry] {
        let (weekStart, weekEnd) = getCurrentWeekBoundaries()
        return getEntriesForRange(start: weekStart, end: weekEnd)
    }

    // MARK: - Month Summary

    /// Builds a MonthSummary for the specified calendar month (or current month if nil).
    /// Shows every Mon–Sun week that overlaps the month (skipping empty past weeks).
    func getMonthSummary(for date: Date? = nil) async -> MonthSummary {
        let targetDate = date ?? Date()
        let cal = Calendar.current

        // 1st of target month (midnight)
        let monthStart = configEventDate(for: targetDate)

        // Monday of the week that contains the 1st of the month
        // (may be in the previous month, e.g. April 1 is Wed → week starts March 30)
        let msWeekday = cal.dateComponents([.weekday], from: monthStart).weekday ?? 1
        let daysToMonday = (msWeekday == 1) ? -6 : (2 - msWeekday)
        let firstWeekStart = cal.startOfDay(for: cal.date(byAdding: .day, value: daysToMonday, to: monthStart)!)

        // Monday of the actual current week (for determining which week is "current")
        let today = Date()
        let todayWeekday = cal.dateComponents([.weekday], from: today).weekday ?? 1
        let daysToThisMonday = (todayWeekday == 1) ? -6 : (2 - todayWeekday)
        let currentWeekStart = cal.startOfDay(for: cal.date(byAdding: .day, value: daysToThisMonday, to: today)!)

        // Load rate map once for the whole month
        let config = loadMonthConfig(for: targetDate)
        let rateMap: [String: Double?] = config.map {
            Dictionary(uniqueKeysWithValues: $0.projects.map { ($0.name, $0.hourlyRate) })
        } ?? [:]

        // Iterate week by week from firstWeekStart through currentWeekStart,
        // but never past the end of the target month.
        let nextMonthStart = cal.date(byAdding: .month, value: 1, to: monthStart)!
        var weekBlocks: [WeekBlock] = []
        var weekStart = firstWeekStart

        while weekStart <= currentWeekStart && weekStart < nextMonthStart {
            let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
            let isCurrent = weekStart == currentWeekStart
            let entries = getEntriesForRange(start: weekStart, end: weekEnd)

            // Skip empty past weeks
            if !isCurrent && entries.isEmpty {
                weekStart = weekEnd
                continue
            }

            // Aggregate by project and collect individual entries
            var projectMap: [String: (actual: TimeInterval, rounded: TimeInterval, count: Int, entries: [TimeEntry])] = [:]
            for entry in entries {
                if var ex = projectMap[entry.project] {
                    ex.actual  += entry.duration
                    ex.rounded += entry.roundedDuration
                    ex.count   += 1
                    ex.entries.append(entry)
                    projectMap[entry.project] = ex
                } else {
                    projectMap[entry.project] = (entry.duration, entry.roundedDuration, 1, [entry])
                }
            }

            var summaries = projectMap
                .map { ProjectSummary(projectName: $0.key,
                                      totalDuration: $0.value.actual,
                                      totalRoundedDuration: $0.value.rounded,
                                      entryCount: $0.value.count,
                                      entries: $0.value.entries.sorted { $0.startDate < $1.startDate }) }
                .sorted { $0.totalRoundedDuration > $1.totalRoundedDuration }

            summaries = summaries.map { s in
                var s = s; s.hourlyRate = rateMap[s.projectName] ?? nil; return s
            }

            weekBlocks.append(WeekBlock(weekStart: weekStart, weekEnd: weekEnd,
                                        summaries: summaries, isCurrentWeek: isCurrent))
            weekStart = weekEnd
        }

        return MonthSummary(monthStart: monthStart, weekBlocks: weekBlocks)
    }

    // MARK: - Month Config (Project Definitions)

    /// Returns midnight on the 1st of the month containing `date`
    private func configEventDate(for date: Date) -> Date {
        let cal = Calendar.current
        let components = cal.dateComponents([.year, .month], from: date)
        return cal.date(from: components)!
    }

    /// Loads the most recent MonthConfig at or before the month of `date`.
    /// Walks backwards up to 12 months if no config exists for the given month.
    func loadMonthConfig(for date: Date) -> MonthConfig? {
        guard hasAccess else { return nil }
        guard let tendCalendar = eventStore.calendars(for: .event)
                .first(where: { $0.title == calendarName }) else { return nil }

        let targetDate = configEventDate(for: date)
        let searchStart = Calendar.current.date(byAdding: .month, value: -12, to: targetDate)!
        let searchEnd = Calendar.current.date(byAdding: .day, value: 1, to: targetDate)!

        let predicate = eventStore.predicateForEvents(
            withStart: searchStart,
            end: searchEnd,
            calendars: [tendCalendar]
        )
        let events = eventStore.events(matching: predicate)

        let configEvents = events
            .filter { $0.title == "TEND_CONFIG" && $0.startDate <= searchEnd }
            .sorted { $0.startDate > $1.startDate }

        guard let mostRecent = configEvents.first,
              let notes = mostRecent.notes,
              let data = notes.data(using: .utf8) else { return nil }

        return try? JSONDecoder().decode(MonthConfig.self, from: data)
    }

    /// Saves a MonthConfig as a TEND_CONFIG event on the 1st of `date`'s month.
    /// Updates an existing event if one already exists for that month.
    func saveMonthConfig(_ config: MonthConfig, for date: Date) async {
        guard hasAccess else { return }
        guard let tendCalendar = getOrCreateCalendar() else { return }

        let targetDate = configEventDate(for: date)
        let endDate = Calendar.current.date(byAdding: .minute, value: 1, to: targetDate)!

        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8) else { return }

        // Search for existing TEND_CONFIG event on the 1st of this month
        let searchEnd = Calendar.current.date(byAdding: .day, value: 1, to: targetDate)!
        let predicate = eventStore.predicateForEvents(
            withStart: targetDate,
            end: searchEnd,
            calendars: [tendCalendar]
        )
        let existingEvent = eventStore.events(matching: predicate)
            .first(where: { $0.title == "TEND_CONFIG" })

        let event = existingEvent ?? EKEvent(eventStore: eventStore)
        if existingEvent == nil {
            event.title = "TEND_CONFIG"
            event.startDate = targetDate
            event.endDate = endDate
            event.calendar = tendCalendar
        }
        event.notes = json

        do {
            try eventStore.save(event, span: .thisEvent)
            print("✓ Saved TEND_CONFIG for \(targetDate)")
            await MainActor.run { currentMonthProjects = config.projects }
        } catch {
            print("❌ Failed to save TEND_CONFIG: \(error)")
        }
    }

    /// Loads the current month's project definitions and publishes them.
    /// Synchronous — safe to call on the main thread before building views.
    func refreshCurrentMonthProjects() {
        guard hasAccess else { return }
        if let config = loadMonthConfig(for: Date()) {
            currentMonthProjects = config.projects
        }
    }
}
