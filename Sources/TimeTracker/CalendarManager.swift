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

/// Which dedicated calendar an entry belongs to. Work entries feed the billing
/// summaries; break entries are kept in their own calendar so unbillable time
/// can never leak into revenue figures.
enum CalendarRole {
    case work
    case breaks

    var calendarName: String {
        switch self {
        case .work:   return "Tend"
        case .breaks: return "Tend Breaks"
        }
    }

    var calendarColor: NSColor {
        switch self {
        case .work:   return NSColor(red: 0.42, green: 0.37, blue: 0.31, alpha: 1.0)   // Muted brown
        case .breaks: return NSColor(red: 0.35, green: 0.52, blue: 0.47, alpha: 1.0)   // Muted teal
        }
    }
}

class CalendarManager: ObservableObject {
    // The store is never touched off `ekQueue`: every public entry point hops onto
    // it via `onEKQueue`, and the private helpers below document that contract.
    // Concurrent access from the cooperative thread pool used to make
    // getOrCreateCalendar fail, so all EventKit I/O funnels through one serial queue.
    private let eventStore = EKEventStore()

    @Published var todaysTotalTime: TimeInterval = 0
    @Published var todaysBreakTime: TimeInterval = 0
    @Published var currentMonthProjects: [ProjectDefinition] = []
    @Published var currentMonthSummary: MonthSummary?

    // Serial queue for all EventKit I/O — keeps the event store off the main thread
    private let ekQueue = DispatchQueue(label: "tend.eventkit", qos: .userInitiated)
    // Cached calendar identifiers so we don't scan all calendars on every operation
    private var cachedCalendarIds: [CalendarRole: String] = [:]

    /// Runs `work` on `ekQueue` and resumes with its result.
    /// Callable from any executor; only the queue ever touches the event store.
    private func onEKQueue<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            ekQueue.async { continuation.resume(returning: work()) }
        }
    }

    init() {
        refreshTodaysTotal()
    }
    
    // =========================================================
    // CALENDAR CONFIGURATION
    // =========================================================
    // Calendar names and colours live on `CalendarRole`; each role gets its own
    // dedicated calendar, created on first use.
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
    
    /// Gets the existing calendar for `role` or creates a new one.
    /// Caches the calendar identifier to avoid scanning all calendars on every call.
    /// MUST run on `ekQueue`.
    private func getOrCreateCalendar(role: CalendarRole) -> EKCalendar? {
        // Fast path: use cached identifier
        if let id = cachedCalendarIds[role],
           let cached = eventStore.calendars(for: .event).first(where: { $0.calendarIdentifier == id }) {
            return cached
        }

        // Scan for existing calendar by name
        let existingCalendars = eventStore.calendars(for: .event)
        if let existing = existingCalendars.first(where: { $0.title == role.calendarName }) {
            cachedCalendarIds[role] = existing.calendarIdentifier
            return existing
        }

        // Create new dedicated calendar
        let calendar = EKCalendar(for: .event, eventStore: eventStore)
        calendar.title = role.calendarName
        calendar.cgColor = role.calendarColor.cgColor

        guard let source = findBestSource() else {
            print("❌ No suitable calendar source found")
            return nil
        }

        calendar.source = source

        do {
            try eventStore.saveCalendar(calendar, commit: true)
            cachedCalendarIds[role] = calendar.calendarIdentifier
            print("✓ Created new calendar: \(role.calendarName) (source: \(source.title))")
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

    /// Saves a completed work session.
    func saveTimeEntry(project: String, description: String, start: Date, end: Date) {
        saveEntry(role: .work,
                  title: "\(project) - \(description)",
                  notes: Self.notes(project: project, description: description, start: start, end: end),
                  start: start, end: end)
    }

    /// Saves a completed break session. Breaks carry no project or description,
    /// and are marked free so they never read as busy time in Calendar.app.
    func saveBreakEntry(start: Date, end: Date) {
        saveEntry(role: .breaks,
                  title: "Break",
                  notes: "Duration: \(Self.durationText(from: start, to: end))\nTracked with Tend",
                  isFree: true,
                  start: start, end: end)
    }

    /// Saves a session as an event in `role`'s calendar.
    /// Runs off the main thread so the main thread is never blocked.
    func saveEntry(role: CalendarRole, title: String, notes: String, isFree: Bool = false, start: Date, end: Date) {
        guard hasAccess else {
            print("❌ No calendar access - cannot save entry")
            showSaveErrorAlert(message: "Calendar access denied. Please grant access in System Settings > Privacy & Security > Calendars.")
            return
        }

        ekQueue.async { [weak self] in
            guard let self else { return }

            guard let calendar = self.getOrCreateCalendar(role: role) else {
                print("❌ Could not get or create the \(role.calendarName) calendar")
                self.showSaveErrorAlert(message: "Failed to create or find the \(role.calendarName) calendar. Please check Calendar.app.")
                return
            }

            let event = EKEvent(eventStore: self.eventStore)
            event.title = title
            event.startDate = start
            event.endDate = end
            event.calendar = calendar
            event.notes = notes
            event.availability = isFree ? .free : .busy
            // EventKit has no API for a calendar's default alert; an event with no
            // alarms still shows Calendar.app's "(default)". Clear it explicitly.
            event.alarms = []

            do {
                try self.eventStore.save(event, span: .thisEvent)
                print("✓ Saved: \"\(title)\" to \(role.calendarName)")

                let totals = self.computeTodayTotals()
                DispatchQueue.main.async {
                    self.todaysTotalTime = totals.work
                    self.todaysBreakTime = totals.breaks
                }
            } catch {
                print("❌ Failed to save event: \(error)")
                self.showSaveErrorAlert(message: "Failed to save time entry: \(error.localizedDescription)")
            }
        }
    }

    private static func notes(project: String, description: String, start: Date, end: Date) -> String {
        """
        Project: \(project)
        Description: \(description)
        Duration: \(durationText(from: start, to: end))
        Tracked with Tend
        """
    }

    private static func durationText(from start: Date, to end: Date) -> String {
        let duration = end.timeIntervalSince(start)
        return "\(Int(duration) / 3600)h \((Int(duration) % 3600) / 60)m \(Int(duration) % 60)s"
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
    
    // MARK: - Calendar Lookup

    /// The existing calendar for `role`, if there is one.
    /// MUST run on `ekQueue`.
    private func tendCalendar(role: CalendarRole) -> EKCalendar? {
        eventStore.calendars(for: .event).first { $0.title == role.calendarName }
    }

    // MARK: - Entry Parsing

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

    /// Fetches every time-entry event in `role`'s calendar within [start, end).
    /// MUST run on `ekQueue`.
    private func rawEntries(role: CalendarRole, from start: Date, to end: Date) -> [EKEvent] {
        guard hasAccess, let calendar = tendCalendar(role: role) else { return [] }

        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [calendar])
        return eventStore.events(matching: predicate).filter { $0.title != "TEND_CONFIG" }
    }

    /// Today's work and break time. MUST run on `ekQueue`.
    private func computeTodayTotals() -> (work: TimeInterval, breaks: TimeInterval) {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay)!

        func total(_ role: CalendarRole) -> TimeInterval {
            rawEntries(role: role, from: startOfDay, to: endOfDay)
                .reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
        }

        return (total(.work), total(.breaks))
    }

    /// Refreshes the published today totals without blocking the main thread
    func refreshTodaysTotal() {
        ekQueue.async { [weak self] in
            guard let self else { return }
            let totals = self.computeTodayTotals()
            DispatchQueue.main.async {
                self.todaysTotalTime = totals.work
                self.todaysBreakTime = totals.breaks
            }
        }
    }

    /// Fetches parsed entries for an arbitrary date range.
    /// MUST run on `ekQueue`.
    private func entriesForRange(role: CalendarRole, start: Date, end: Date) -> [TimeEntry] {
        rawEntries(role: role, from: start, to: end).map { parseTimeEntry(from: $0) }
    }

    /// Fetches parsed time entries between `start` and `end`. Callable from any context.
    func entries(role: CalendarRole = .work, from start: Date, to end: Date) async -> [TimeEntry] {
        await onEKQueue { self.entriesForRange(role: role, start: start, end: end) }
    }

    // MARK: - Month Summary

    /// Builds a MonthSummary for the specified calendar month (or current month if nil).
    /// Shows every Mon–Sun week that overlaps the month (skipping empty past weeks).
    /// Fetches all events in a single EventKit query and partitions by week in memory.
    func getMonthSummary(for date: Date? = nil) async -> MonthSummary {
        let targetDate = date ?? Date()
        return await onEKQueue { self.buildMonthSummary(for: targetDate) }
    }

    /// MUST run on `ekQueue`.
    private func buildMonthSummary(for targetDate: Date) -> MonthSummary {
        let cal = Calendar.current

        // 1st of target month (midnight)
        let monthStart = configEventDate(for: targetDate)

        // Monday of the week that contains the 1st of the month
        let msWeekday = cal.dateComponents([.weekday], from: monthStart).weekday ?? 1
        let daysToMonday = (msWeekday == 1) ? -6 : (2 - msWeekday)
        let firstWeekStart = cal.startOfDay(for: cal.date(byAdding: .day, value: daysToMonday, to: monthStart)!)

        // Monday of the actual current week
        let today = Date()
        let todayWeekday = cal.dateComponents([.weekday], from: today).weekday ?? 1
        let daysToThisMonday = (todayWeekday == 1) ? -6 : (2 - todayWeekday)
        let currentWeekStart = cal.startOfDay(for: cal.date(byAdding: .day, value: daysToThisMonday, to: today)!)

        let nextMonthStart = cal.date(byAdding: .month, value: 1, to: monthStart)!

        // Single EventKit query for the entire visible range instead of one per week
        let rangeEnd = min(cal.date(byAdding: .day, value: 7, to: currentWeekStart)!, nextMonthStart)
        let allEntries = entriesForRange(role: .work, start: firstWeekStart, end: rangeEnd)
        let allBreaks = entriesForRange(role: .breaks, start: firstWeekStart, end: rangeEnd)

        // Load rate map once for the whole month
        let config = loadMonthConfigOnQueue(for: targetDate)
        let rateMap: [String: Double?] = config.map {
            Dictionary(uniqueKeysWithValues: $0.projects.map { ($0.name, $0.hourlyRate) })
        } ?? [:]

        var weekBlocks: [WeekBlock] = []
        var weekStart = firstWeekStart

        while weekStart <= currentWeekStart && weekStart < nextMonthStart {
            let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
            let isCurrent = weekStart == currentWeekStart

            // Partition the already-fetched entries for this week
            let entries = allEntries.filter { $0.startDate >= weekStart && $0.startDate < weekEnd }
            let breaks = allBreaks.filter { $0.startDate >= weekStart && $0.startDate < weekEnd }

            if !isCurrent && entries.isEmpty && breaks.isEmpty {
                weekStart = weekEnd
                continue
            }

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
                                        summaries: summaries, isCurrentWeek: isCurrent,
                                        breakDuration: breaks.reduce(0) { $0 + $1.duration }))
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
    /// Callable from any context.
    func loadMonthConfig(for date: Date) async -> MonthConfig? {
        await onEKQueue { self.loadMonthConfigOnQueue(for: date) }
    }

    /// MUST run on `ekQueue`.
    private func loadMonthConfigOnQueue(for date: Date) -> MonthConfig? {
        let targetDate = configEventDate(for: date)
        let searchStart = Calendar.current.date(byAdding: .month, value: -12, to: targetDate)!
        let searchEnd = Calendar.current.date(byAdding: .day, value: 1, to: targetDate)!

        return decodeMostRecentConfig(from: configEvents(from: searchStart, to: searchEnd),
                                      before: targetDate)
    }

    /// All TEND_CONFIG events in [start, end), newest first.
    /// MUST run on `ekQueue`.
    private func configEvents(from start: Date, to end: Date) -> [EKEvent] {
        guard hasAccess, let tendCalendar = tendCalendar(role: .work) else { return [] }

        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [tendCalendar])
        return eventStore.events(matching: predicate)
            .filter { $0.title == "TEND_CONFIG" }
            .sorted { $0.startDate > $1.startDate }
    }

    /// Most recent config starting before the day after `monthStart`, decoded from its notes.
    private func decodeMostRecentConfig(from events: [EKEvent], before monthStart: Date) -> MonthConfig? {
        let cutoff = Calendar.current.date(byAdding: .day, value: 1, to: monthStart)!

        guard let mostRecent = events.first(where: { $0.startDate < cutoff }),
              let notes = mostRecent.notes,
              let data = notes.data(using: .utf8) else { return nil }

        return try? JSONDecoder().decode(MonthConfig.self, from: data)
    }

    /// Saves a MonthConfig as a TEND_CONFIG event on the 1st of `date`'s month.
    /// Updates an existing event if one already exists for that month.
    /// Callable from any context.
    func saveMonthConfig(_ config: MonthConfig, for date: Date) async {
        guard hasAccess else { return }
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8) else { return }

        let saved = await onEKQueue { self.writeMonthConfig(json: json, for: date) }
        guard saved else { return }

        await MainActor.run { currentMonthProjects = config.projects }
    }

    /// MUST run on `ekQueue`.
    private func writeMonthConfig(json: String, for date: Date) -> Bool {
        guard let tendCalendar = getOrCreateCalendar(role: .work) else { return false }

        let targetDate = configEventDate(for: date)
        let endDate = Calendar.current.date(byAdding: .minute, value: 1, to: targetDate)!

        // Search for an existing TEND_CONFIG event on the 1st of this month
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
            return true
        } catch {
            print("❌ Failed to save TEND_CONFIG: \(error)")
            return false
        }
    }

    // MARK: - Year Summary

    /// Fetches all 12 months for the given year in a single EventKit query, plus one
    /// config query, then partitions by month and applies per-month billing rates.
    func getYearSummary(for year: Int) async -> [MonthRevenueSummary] {
        await onEKQueue { self.buildYearSummary(for: year) }
    }

    /// MUST run on `ekQueue`.
    private func buildYearSummary(for year: Int) -> [MonthRevenueSummary] {
        let cal = Calendar.current
        guard let yearStart = cal.date(from: DateComponents(year: year, month: 1, day: 1)),
              let yearEnd   = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1))
        else { return [] }

        let allEntries = entriesForRange(role: .work, start: yearStart, end: yearEnd)
        // One config query for the whole year — every month may fall back up to 12 months
        let yearConfigs = configEvents(from: cal.date(byAdding: .month, value: -12, to: yearStart)!,
                                       to: yearEnd)
        let today = Date()

        return (1...12).compactMap { month -> MonthRevenueSummary? in
            guard let monthStart = cal.date(from: DateComponents(year: year, month: month, day: 1)),
                  let monthEnd   = cal.date(byAdding: .month, value: 1, to: monthStart)
            else { return nil }

            if monthStart > today {
                return MonthRevenueSummary(monthStart: monthStart, totalRoundedDuration: 0, revenue: nil, isFuture: true)
            }

            let entries = allEntries.filter { $0.startDate >= monthStart && $0.startDate < monthEnd }
            let totalRounded = entries.reduce(0.0) { $0 + $1.roundedDuration }

            var rateMap: [String: Double] = [:]
            if let projects = decodeMostRecentConfig(from: yearConfigs, before: monthStart)?.projects {
                for p in projects { if let r = p.hourlyRate { rateMap[p.name] = r } }
            }

            var projectDurations: [String: TimeInterval] = [:]
            for entry in entries { projectDurations[entry.project, default: 0] += entry.roundedDuration }

            var revenue: Double? = nil
            for (project, duration) in projectDurations {
                if let rate = rateMap[project] {
                    revenue = (revenue ?? 0) + (duration / 3600.0) * rate
                }
            }

            return MonthRevenueSummary(monthStart: monthStart, totalRoundedDuration: totalRounded, revenue: revenue, isFuture: false)
        }
    }

    /// Pre-loads the current month summary so the first popover open is instant.
    func prefetchMonthSummary() {
        Task { [weak self] in
            guard let self else { return }
            let summary = await self.getMonthSummary()
            await MainActor.run { self.currentMonthSummary = summary }
        }
    }

    /// Loads the current month's project definitions and publishes them without blocking the main thread.
    func refreshCurrentMonthProjects() {
        ekQueue.async { [weak self] in
            guard let self, self.hasAccess else { return }
            if let config = self.loadMonthConfigOnQueue(for: Date()) {
                DispatchQueue.main.async { self.currentMonthProjects = config.projects }
            }
        }
    }
}
