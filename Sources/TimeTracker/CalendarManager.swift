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
enum CalendarRole: String {
    case work
    case personal
    case breaks

    var calendarName: String {
        switch self {
        case .work:     return "Tend"
        case .personal: return "Tend Personal"
        case .breaks:   return "Tend Breaks"
        }
    }

    var calendarColor: NSColor {
        switch self {
        case .work:     return NSColor(red: 0.42, green: 0.37, blue: 0.31, alpha: 1.0)   // Muted brown
        case .personal: return NSColor(red: 0.48, green: 0.40, blue: 0.58, alpha: 1.0)   // Muted violet
        case .breaks:   return NSColor(red: 0.35, green: 0.52, blue: 0.47, alpha: 1.0)   // Muted teal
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
    /// Personal time has no rate, so it is reported separately from work totals.
    @Published var todaysPersonalTime: TimeInterval = 0
    /// Open personal todos from the next week, read from the personal calendar.
    @Published var personalTodos: [PersonalTodo] = []
    /// Sessions written to defaults because the calendar write failed. Surfaced so a
    /// stuck save can't go unnoticed.
    @Published var pendingEntries: [PendingEntry] = []
    @Published var currentMonthProjects: [ProjectDefinition] = []
    /// Every project Tend has ever been configured with, newest config first, plus
    /// names used in entries but no longer configured — the picker shows them all.
    @Published var knownProjects: [String] = []
    @Published var currentMonthSummary: MonthSummary?
    /// Bumped whenever "today" or the calendar contents are re-read. Views that
    /// cache a build (the month summary carries a week-number snapshot) reload
    /// on this instead of on a value that may not change — a fresh day with the
    /// same totals still needs a rebuild, or the previous week stays "current".
    @Published private(set) var refreshToken = 0

    // Serial queue for all EventKit I/O — keeps the event store off the main thread
    private let ekQueue = DispatchQueue(label: "tend.eventkit", qos: .userInitiated)
    // Cached calendar identifiers so we don't scan all calendars on every operation
    private var cachedCalendarIds: [CalendarRole: String] = [:]
    private static let pendingEntriesKey = "Tend.pendingEntries"
    private var hasReportedAccessProblem = false

    /// Runs `work` on `ekQueue` and resumes with its result.
    /// Callable from any executor; only the queue ever touches the event store.
    private func onEKQueue<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            ekQueue.async { continuation.resume(returning: work()) }
        }
    }

    init() {
        pendingEntries = loadPendingEntries()
        observeStoreChanges()
        observeDayChanges()
        refreshTodaysTotal()
    }

    /// Fires at local midnight. Without it a summary built yesterday keeps
    /// yesterday's week marked current — the bug shows up every Monday.
    private func observeDayChanges() {
        NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.refreshTodaysTotal()
            self?.prefetchMonthSummary()
        }
    }

    /// EventKit posts this whenever the calendar database changes underneath us —
    /// an iCloud resync, a Calendar.app edit, a daemon restart. Without it the store
    /// keeps serving a stale cache, which shows up as an app with no calendars at all.
    private func observeStoreChanges() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: nil
        ) { [weak self] _ in
            self?.handleStoreChange()
        }
    }

    private func handleStoreChange() {
        ekQueue.async { [weak self] in
            guard let self else { return }

            // `reset()` is the documented response to this notification: it drops the
            // store's caches so the next query re-reads the database.
            self.eventStore.reset()
            // Identifiers can be re-issued after a resync, so cached ones are worthless
            self.cachedCalendarIds.removeAll()

            let totals = self.computeTodayTotals()
            let summary = self.buildMonthSummary(for: Date())
            let projects = self.loadMonthConfigOnQueue(for: Date())?.projects
            let knownProjects = self.buildKnownProjectsOnQueue()
            let todos = self.personalTodosOnQueue()

            DispatchQueue.main.async {
                self.todaysTotalTime = totals.work
                self.todaysBreakTime = totals.breaks
                self.todaysPersonalTime = totals.personal
                self.personalTodos = todos
                self.currentMonthSummary = summary
                if let projects { self.currentMonthProjects = projects }
                self.knownProjects = knownProjects
                self.refreshToken &+= 1
            }

            // A resync is exactly when a write that failed earlier can succeed
            self.flushPendingEntriesOnQueue()
        }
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
        let calendars = allCalendars()

        // Fast path: use cached identifier
        if let id = cachedCalendarIds[role],
           let cached = calendars.first(where: { $0.calendarIdentifier == id }) {
            return cached
        }

        // Scan for existing calendar by name
        if let existing = calendars.first(where: { $0.title == role.calendarName }) {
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

    /// Saves a completed personal session as a time slot. Same event shape as a
    /// work session so it parses as a `TimeEntry`, but it lives in the personal
    /// calendar and therefore never reaches billing totals.
    func savePersonalEntry(project: String, description: String, start: Date, end: Date) {
        saveEntry(role: .personal,
                  title: Self.personalTitle(project: project, description: description),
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

    // MARK: - Saving before suspend

    /// Saves a completed work session, finishing before the call returns.
    func saveTimeEntryImmediately(project: String, description: String, start: Date, end: Date) {
        saveEntryImmediately(role: .work,
                             title: "\(project) - \(description)",
                             notes: Self.notes(project: project, description: description, start: start, end: end),
                             start: start, end: end)
    }

    /// Saves a completed personal session, finishing before the call returns.
    func savePersonalEntryImmediately(project: String, description: String, start: Date, end: Date) {
        saveEntryImmediately(role: .personal,
                             title: Self.personalTitle(project: project, description: description),
                             notes: Self.notes(project: project, description: description, start: start, end: end),
                             start: start, end: end)
    }

    /// Saves a completed break session, finishing before the call returns.
    func saveBreakEntryImmediately(start: Date, end: Date) {
        saveEntryImmediately(role: .breaks,
                             title: "Break",
                             notes: "Duration: \(Self.durationText(from: start, to: end))\nTracked with Tend",
                             isFree: true,
                             start: start, end: end)
    }

    /// `saveEntry`, but synchronous — returns only once the session is in the
    /// calendar or in the retry queue.
    ///
    /// For the moment before the machine sleeps: the process can be frozen as
    /// soon as the sleep handler returns, so an async write may never run.
    func saveEntryImmediately(role: CalendarRole, title: String, notes: String, isFree: Bool = false, start: Date, end: Date) {
        ekQueue.sync {
            guard hasAccess else {
                print("❌ No calendar access — keeping \"\(title)\" for retry")
                showCalendarAccessAlert()
                enqueuePendingEntry(role: role, title: title, notes: notes,
                                    isFree: isFree, start: start, end: end)
                return
            }

            if write(role: role, title: title, notes: notes,
                     isFree: isFree, start: start, end: end) {
                flushPendingEntriesOnQueue()
            } else {
                enqueuePendingEntry(role: role, title: title, notes: notes,
                                    isFree: isFree, start: start, end: end)
            }
        }
    }

    /// Saves a session as an event in `role`'s calendar.
    /// Runs off the main thread so the main thread is never blocked.
    ///
    /// A session that cannot be written is kept in defaults and retried later —
    /// EventKit hiccups must never cost tracked time.
    func saveEntry(role: CalendarRole, title: String, notes: String, isFree: Bool = false, start: Date, end: Date) {
        guard hasAccess else {
            print("❌ No calendar access — keeping \"\(title)\" for retry")
            showCalendarAccessAlert()
            ekQueue.async { [weak self] in
                self?.enqueuePendingEntry(role: role, title: title, notes: notes,
                                          isFree: isFree, start: start, end: end)
            }
            return
        }

        ekQueue.async { [weak self] in
            guard let self else { return }

            guard self.write(role: role, title: title, notes: notes,
                             isFree: isFree, start: start, end: end) else {
                self.enqueuePendingEntry(role: role, title: title, notes: notes,
                                         isFree: isFree, start: start, end: end)
                return
            }

            // The store is working again — drain anything queued earlier
            self.flushPendingEntriesOnQueue()
        }
    }

    /// Performs the EventKit write. MUST run on `ekQueue`.
    private func write(role: CalendarRole, title: String, notes: String, isFree: Bool, start: Date, end: Date) -> Bool {
        guard let calendar = getOrCreateCalendar(role: role) else {
            print("❌ Could not get or create the \(role.calendarName) calendar (\(storeDiagnostics()))")
            return false
        }

        let event = EKEvent(eventStore: eventStore)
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
            try eventStore.save(event, span: .thisEvent)
            print("✓ Saved: \"\(title)\" to \(role.calendarName)")
            hasReportedAccessProblem = false
            publishTodayTotals()
            return true
        } catch {
            print("❌ Failed to save event: \(error) (\(storeDiagnostics()))")
            return false
        }
    }

    // MARK: - Unwritten entries

    /// Retries every session that could not be written earlier, oldest first.
    /// Callable from any context.
    func flushPendingEntries() {
        ekQueue.async { [weak self] in
            self?.flushPendingEntriesOnQueue()
        }
    }

    /// MUST run on `ekQueue`.
    private func enqueuePendingEntry(role: CalendarRole, title: String, notes: String, isFree: Bool, start: Date, end: Date) {
        var pending = loadPendingEntries()
        pending.append(PendingEntry(role: role.rawValue, title: title, notes: notes,
                                    isFree: isFree, start: start, end: end))
        pendingEntries = pending
        savePendingEntries(pending)
        print("⚠️ \(pending.count) unsaved entr\(pending.count == 1 ? "y" : "ies") queued for retry")
    }

    /// Stops at the first failure, so a still-broken store doesn't spin.
    /// MUST run on `ekQueue`.
    private func flushPendingEntriesOnQueue() {
        var queue = loadPendingEntries()
        guard !queue.isEmpty else { return }

        let queued = queue.count
        while let entry = queue.first {
            guard write(role: entry.calendarRole, title: entry.title, notes: entry.notes,
                        isFree: entry.isFree, start: entry.start, end: entry.end) else { break }
            queue.removeFirst()
        }

        guard queue.count != queued else { return }

        pendingEntries = queue
        savePendingEntries(queue)
        print("✓ Recovered \(queued - queue.count) queued entr\(queued - queue.count == 1 ? "y" : "ies")")
    }

    /// MUST run on `ekQueue`.
    private func loadPendingEntries() -> [PendingEntry] {
        guard let data = UserDefaults.standard.data(forKey: Self.pendingEntriesKey) else { return [] }
        return (try? JSONDecoder().decode([PendingEntry].self, from: data)) ?? []
    }

    /// MUST run on `ekQueue`.
    private func savePendingEntries(_ entries: [PendingEntry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: Self.pendingEntriesKey)
    }

    /// MUST run on `ekQueue`.
    private func publishTodayTotals() {
        let totals = computeTodayTotals()
        let todos = personalTodosOnQueue()
        DispatchQueue.main.async {
            self.todaysTotalTime = totals.work
            self.todaysBreakTime = totals.breaks
            self.todaysPersonalTime = totals.personal
            self.personalTodos = todos
            self.refreshToken &+= 1
        }
    }

    /// A personal slot without a note is just the todo title, never "Todo - ".
    private static func personalTitle(project: String, description: String) -> String {
        description.isEmpty ? project : "\(project) - \(description)"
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

    
    // MARK: - Calendar Lookup

    /// The existing calendar for `role`, if there is one.
    /// MUST run on `ekQueue`.
    private func tendCalendar(role: CalendarRole) -> EKCalendar? {
        allCalendars().first { $0.title == role.calendarName }
    }

    /// The store's calendars, recovering once from the stale-empty state EventKit
    /// gets into after a resync or a daemon restart: every query returns nothing,
    /// which is what an app with "no calendars" and a failing save looks like.
    /// MUST run on `ekQueue`.
    private func allCalendars() -> [EKCalendar] {
        let calendars = eventStore.calendars(for: .event)
        guard calendars.isEmpty, eventStore.sources.isEmpty else {
            hasReportedAccessProblem = false
            return calendars
        }

        print("⚠️ EventKit returned no calendars and no sources — resetting the store")
        eventStore.reset()
        cachedCalendarIds.removeAll()

        let recovered = eventStore.calendars(for: .event)
        print("   after reset: \(recovered.count) calendars, \(eventStore.sources.count) sources, "
              + "authorization=\(EKEventStore.authorizationStatus(for: .event).rawValue)")

        // Still nothing: the grant itself is stale (an ad-hoc build changes the
        // signature) and only the user can restore it
        if recovered.isEmpty { showCalendarAccessAlert() }
        return recovered
    }

    /// Printed alongside write failures so the next occurrence is diagnosable.
    /// MUST run on `ekQueue`.
    private func storeDiagnostics() -> String {
        let authorization = EKEventStore.authorizationStatus(for: .event)
        return "calendars=\(eventStore.calendars(for: .event).count) "
            + "sources=\(eventStore.sources.count) "
            + "authorization=\(authorization.rawValue)"
    }

    /// Tells the user their calendars are unreachable. Once per session, and only
    /// when acting is up to them — a write that failed while access is fine is
    /// queued instead of interrupting.
    func showCalendarAccessAlert() {
        guard !hasReportedAccessProblem else { return }
        hasReportedAccessProblem = true

        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Calendar Access Required"
            alert.informativeText = "Tend could not read your calendars. Grant access in System Settings > Privacy & Security > Calendars, then quit and reopen Tend."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Later")

            if alert.runModal() == .alertFirstButtonReturn {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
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

    /// Today's work, personal, and break time. MUST run on `ekQueue`.
    private func computeTodayTotals() -> (work: TimeInterval, personal: TimeInterval, breaks: TimeInterval) {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay)!

        // Personal todos live in the same calendar but are not time — only the
        // tracked slots may count toward "personal today".
        func total(_ role: CalendarRole) -> TimeInterval {
            entriesForRange(role: role, start: startOfDay, end: endOfDay)
                .reduce(0) { $0 + $1.duration }
        }

        return (total(.work), total(.personal), total(.breaks))
    }

    /// Refreshes the published today totals without blocking the main thread
    func refreshTodaysTotal() {
        ekQueue.async { [weak self] in
            guard let self else { return }
            let totals = self.computeTodayTotals()
            DispatchQueue.main.async {
                self.todaysTotalTime = totals.work
                self.todaysBreakTime = totals.breaks
                self.todaysPersonalTime = totals.personal
                self.refreshToken &+= 1
            }
        }
    }

    /// Fetches parsed entries for an arbitrary date range.
    ///
    /// The personal calendar holds todos and tracked slots side by side; only the
    /// slots Tend wrote (they carry `Project:` notes) are time entries. Todos must
    /// never show up as `00:00–23:59` sessions in the day stats.
    /// MUST run on `ekQueue`.
    private func entriesForRange(role: CalendarRole, start: Date, end: Date) -> [TimeEntry] {
        let events = rawEntries(role: role, from: start, to: end)
        let slots = role == .personal
            ? events.filter { ($0.notes ?? "").contains("Project:") }
            : events
        return slots.map { parseTimeEntry(from: $0) }
    }

    /// Fetches parsed time entries between `start` and `end`. Callable from any context.
    func entries(role: CalendarRole = .work, from start: Date, to end: Date) async -> [TimeEntry] {
        await onEKQueue { self.entriesForRange(role: role, start: start, end: end) }
    }

    // MARK: - Personal Todos
    //
    // The list is a plain JSON file in Application Support, so it never shows up
    // in Calendar.app and editing it costs no calendar writes. Tracked personal
    // sessions are still written as real time-slot events — that part belongs in
    // the calendar. One-time migration imports the old per-event todos and the
    // old `TEND_TODOS` JSON event, then removes both from the calendar.

    private static let todoMarker = "TEND_TODOS"

    private static let todoStoreURL: URL = {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tend", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("todos.json")
    }()

    /// MUST run on `ekQueue`.
    private func personalTodosOnQueue() -> [PersonalTodo] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        guard let end = cal.date(byAdding: .day, value: 7, to: start) else { return [] }
        return personalTodosOnQueue(from: start, to: end)
    }

    /// Upcoming slots plus every unscheduled todo. MUST run on `ekQueue`.
    private func personalTodosOnQueue(from start: Date, to end: Date) -> [PersonalTodo] {
        loadTodoList().todos
            .compactMap { self.todo(from: $0) }
            .filter { todo in
                guard let slotStart = todo.startDate, let slotEnd = todo.endDate else { return true }
                return slotEnd > start && slotStart < end
            }
            .sorted { a, b in
                switch (a.startDate, b.startDate) {
                case let (l?, r?): return l < r
                case (nil, _?):    return false
                case (_?, nil):    return true
                case (nil, nil):   return a.title < b.title
                }
            }
    }

    /// MUST run on `ekQueue`.
    private func todo(from item: PersonalTodoList.Item) -> PersonalTodo? {
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return PersonalTodo(id: item.id, title: title,
                            startDate: item.slotStart, endDate: item.slotEnd)
    }

    /// MUST run on `ekQueue`.
    private func loadTodoList() -> PersonalTodoList {
        guard let data = try? Data(contentsOf: Self.todoStoreURL),
              let list = try? JSONDecoder().decode(PersonalTodoList.self, from: data) else {
            return PersonalTodoList()
        }
        return list
    }

    /// MUST run on `ekQueue`.
    @discardableResult
    private func writeTodoList(_ list: PersonalTodoList) -> Bool {
        guard let data = try? JSONEncoder().encode(list) else { return false }
        do {
            try data.write(to: Self.todoStoreURL, options: .atomic)
            return true
        } catch {
            print("❌ Failed to save todos: \(error)")
            return false
        }
    }

    /// The editor's working set: the whole list, no date window.
    func editablePersonalTodos() async -> [PersonalTodo] {
        await onEKQueue {
            self.migrateTodosIfNeededOnQueue()
            return self.loadTodoList().todos.compactMap { self.todo(from: $0) }
        }
    }

    /// Creates (`id == nil`) or updates a todo.
    func savePersonalTodo(id: String?, title: String, start: Date?, end: Date?) async -> Bool {
        await onEKQueue {
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return false }

            self.migrateTodosIfNeededOnQueue()
            var list = self.loadTodoList()
            if let id, let idx = list.todos.firstIndex(where: { $0.id == id }) {
                list.todos[idx].title = title
                list.todos[idx].slotStart = start
                list.todos[idx].slotEnd = end
            } else {
                list.todos.append(PersonalTodoList.Item(id: UUID().uuidString, title: title,
                                                        slotStart: start, slotEnd: end))
            }
            return self.writeTodoList(list)
        }
    }

    /// Removes a todo from the list.
    func deletePersonalTodo(id: String) async -> Bool {
        await onEKQueue {
            self.migrateTodosIfNeededOnQueue()
            var list = self.loadTodoList()
            let before = list.todos.count
            list.todos.removeAll { $0.id == id }
            guard list.todos.count != before else { return false }
            return self.writeTodoList(list)
        }
    }

    /// MUST run on `ekQueue`.
    private func decodeTodoList(from event: EKEvent) -> PersonalTodoList? {
        guard let notes = event.notes, let data = notes.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PersonalTodoList.self, from: data)
    }

    /// One-time move out of the calendar. Imports the old `TEND_TODOS` JSON event
    /// or the older per-event todos, writes the file, then deletes what it
    /// imported so nothing is left behind in Calendar.app.
    /// MUST run on `ekQueue`.
    private func migrateTodosIfNeededOnQueue() {
        guard !FileManager.default.fileExists(atPath: Self.todoStoreURL.path),
              hasAccess,
              let calendar = getOrCreateCalendar(role: .personal) else { return }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .month, value: -6, to: today)!
        let end = cal.date(byAdding: .month, value: 6, to: today)!
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [calendar])
        let events = eventStore.events(matching: predicate)

        var list = PersonalTodoList()
        var obsolete: [EKEvent] = []

        // A list already stored as the monthly TEND_TODOS JSON event
        if let marker = events.first(where: { $0.title == Self.todoMarker }),
           let stored = decodeTodoList(from: marker) {
            list = stored
            obsolete.append(marker)
        }

        // Older per-event todos: anything in the personal calendar that Tend did
        // not write as a tracked slot (`Project:` notes).
        for event in events where event.title != Self.todoMarker {
            guard !(event.notes ?? "").contains("Project:"),
                  let title = event.title?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { continue }
            if !list.todos.contains(where: { $0.title == title }) {
                list.todos.append(PersonalTodoList.Item(id: UUID().uuidString, title: title,
                                                        slotStart: event.isAllDay ? nil : event.startDate,
                                                        slotEnd: event.isAllDay ? nil : event.endDate))
            }
            obsolete.append(event)
        }

        guard !obsolete.isEmpty, writeTodoList(list) else { return }
        for event in obsolete {
            try? eventStore.remove(event, span: .thisEvent)
        }
        print("✓ Imported \(list.todos.count) personal todos, removed \(obsolete.count) calendar events")
    }

    /// Reloads `personalTodos` off the main thread.
    func refreshPersonalTodos() {
        ekQueue.async { [weak self] in
            guard let self else { return }
            self.migrateTodosIfNeededOnQueue()
            let todos = self.personalTodosOnQueue()
            DispatchQueue.main.async { self.personalTodos = todos }
        }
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

        // Every Mon–Sun week shown in the matrix: from the week containing the 1st
        // up to (and including) the current week.
        var weekStarts: [Date] = []
        var cursor = firstWeekStart
        while cursor <= currentWeekStart && cursor < nextMonthStart {
            weekStarts.append(cursor)
            cursor = cal.date(byAdding: .day, value: 7, to: cursor)!
        }

        // Single EventKit query covering the whole visible range — through the end
        // of the last block, so a current week that spills into the next month is
        // still complete.
        let rangeEnd = weekStarts.last.map { cal.date(byAdding: .day, value: 7, to: $0)! } ?? firstWeekStart
        let allEntries = entriesForRange(role: .work, start: firstWeekStart, end: rangeEnd)
        let allBreaks = entriesForRange(role: .breaks, start: firstWeekStart, end: rangeEnd)

        // Load rate map once for the whole month
        let config = loadMonthConfigOnQueue(for: targetDate)
        let rateMap: [String: Double?] = config.map {
            Dictionary(uniqueKeysWithValues: $0.projects.map { ($0.name, $0.hourlyRate) })
        } ?? [:]

        var weekBlocks: [WeekBlock] = []

        for weekStart in weekStarts {
            let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
            let isCurrent = weekStart == currentWeekStart

            // Partition the already-fetched entries for this week
            let entries = allEntries.filter { $0.startDate >= weekStart && $0.startDate < weekEnd }
            let breaks = allBreaks.filter { $0.startDate >= weekStart && $0.startDate < weekEnd }

            if !isCurrent && entries.isEmpty && breaks.isEmpty {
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
                                      entries: $0.value.entries.sorted { $0.startDate < $1.startDate }) }
                .sorted { $0.totalRoundedDuration > $1.totalRoundedDuration }

            summaries = summaries.map { s in
                var s = s; s.hourlyRate = rateMap[s.projectName] ?? nil; return s
            }

            weekBlocks.append(WeekBlock(weekStart: weekStart,
                                        summaries: summaries, isCurrentWeek: isCurrent,
                                        breakDuration: breaks.reduce(0) { $0 + $1.duration }))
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

        guard let mostRecent = events.first(where: { $0.startDate < cutoff }) else { return nil }
        return decodeConfig(from: mostRecent)
    }

    /// MUST run on `ekQueue`.
    private func decodeConfig(from event: EKEvent) -> MonthConfig? {
        guard let notes = event.notes, let data = notes.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(MonthConfig.self, from: data)
    }

    /// The chooser's project list: the newest config's active projects, plus any
    /// project tracked *since that config was last saved*. Older configs are not
    /// merged in — removing or deactivating a project in settings must make it
    /// disappear instead of being resurrected by history.
    /// MUST run on `ekQueue`.
    private func buildKnownProjectsOnQueue() -> [String] {
        let cal = Calendar.current
        let now = Date()
        let thisMonth = configEventDate(for: now)

        var names: [String] = []
        var seen = Set<String>()
        func add(_ raw: String) {
            let name = raw.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name != "Uncategorized", seen.insert(name).inserted else { return }
            names.append(name)
        }

        let horizon = cal.date(byAdding: .month, value: -12, to: thisMonth)!
        let cutoff = cal.date(byAdding: .day, value: 1, to: thisMonth)!
        let configs = configEvents(from: horizon, to: cutoff)

        if let newest = configs.first(where: { $0.startDate < cutoff }),
           let config = decodeConfig(from: newest) {
            config.projects.filter { $0.isActive }.forEach { add($0.name) }

            // Ad-hoc projects started outside settings still deserve a button,
            // but only while they are newer than the last config save.
            if let modified = newest.lastModifiedDate {
                for entry in entriesForRange(role: .work, start: modified, end: now) {
                    add(entry.project)
                }
            }
        } else {
            // No config at all: fall back to what has actually been tracked
            let entriesStart = cal.date(byAdding: .day, value: -90, to: cal.startOfDay(for: now))!
            for entry in entriesForRange(role: .work, start: entriesStart, end: now) {
                add(entry.project)
            }
        }

        return names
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

    /// Publishes the current month's project definitions and the full project list
    /// without blocking the main thread.
    func refreshCurrentMonthProjects() {
        ekQueue.async { [weak self] in
            guard let self, self.hasAccess else { return }
            let config = self.loadMonthConfigOnQueue(for: Date())
            let known = self.buildKnownProjectsOnQueue()
            DispatchQueue.main.async {
                if let config { self.currentMonthProjects = config.projects }
                self.knownProjects = known
            }
        }
    }
}
