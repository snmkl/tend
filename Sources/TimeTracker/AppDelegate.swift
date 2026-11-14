//
//  AppDelegate.swift
//  TimeTracker
//
//  Manages the menu bar status item, popover, and app lifecycle.
//

import Cocoa
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var statusBarButton: NSStatusBarButton?
    private var updateTimer: Timer?
    private var globalHotKey: HotKey?
    private var breakHotKey: HotKey?
    private var lastDisplayedMenuBarText: String = ""

    static let isDemo = CommandLine.arguments.contains("--demo")

    let timeTrackingManager = TimeTrackingManager()
    let breakManager = BreakManager()
    let calendarManager: CalendarManager = AppDelegate.isDemo ? DemoCalendarManager() : CalendarManager()
    private var backupManager: BackupManager?
    private var statusPublisher: StatusPublisher?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Initialize backupManager before setupMenuBar so the popover gets the real reference
        backupManager = BackupManager(calendarManager: calendarManager)
        statusPublisher = StatusPublisher(timeTracking: timeTrackingManager,
                                          breaks: breakManager,
                                          calendar: calendarManager)
        setupEditMenu()
        setupMenuBar()
        requestCalendarAccess()
        setupGlobalHotkey()
        backupManager?.performDailyBackupIfNeeded()
        observeSleep()

    }

    func applicationWillTerminate(_ notification: Notification) {
        // The process is about to freeze: writes must finish synchronously or
        // the session is lost with it.
        if let entry = timeTrackingManager.stopTracking() {
            saveImmediately(entry)
        }
        if let entry = breakManager.stop() {
            calendarManager.saveBreakEntryImmediately(start: entry.start, end: entry.end)
        }
        statusPublisher?.publish()
    }

    // MARK: - Sleep

    /// Closing the lid ends the session. The interval is recorded at the moment
    /// of sleep rather than stretched to whenever the lid opens again, and it is
    /// written synchronously because the process may be frozen immediately after.
    private func observeSleep() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.endSessionsBeforeSleep()
        }
    }

    private func endSessionsBeforeSleep() {
        if let entry = timeTrackingManager.stopTracking() {
            saveImmediately(entry)
        }

        if let entry = breakManager.stop() {
            calendarManager.saveBreakEntryImmediately(start: entry.start, end: entry.end)
        }

        // No one is there to answer the "finished?" prompt after sleep
        timeTrackingManager.justFinishedTodo = nil

        refreshUpdateTimer()
        updateStatusBarDisplay()
        // The machine is about to freeze: don't wait for the coalescing window.
        statusPublisher?.publish()
    }

    // MARK: - Edit Menu

    /// An accessory app has no main menu by default, so ⌘X / ⌘C / ⌘V / ⌘A are
    /// never dispatched to the field editor. Installing an Edit menu restores
    /// them; it stays invisible because the app has no menu bar of its own.
    private func setupEditMenu() {
        let mainMenu = NSMenu()
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        func add(_ title: String, _ selector: String, _ key: String) {
            let item = NSMenuItem(title: title, action: Selector(selector), keyEquivalent: key)
            editMenu.addItem(item)
        }

        add("Undo",       "undo:",       "z")
        add("Redo",       "redo:",       "Z")
        editMenu.addItem(.separator())
        add("Cut",        "cut:",        "x")
        add("Copy",       "copy:",       "c")
        add("Paste",      "paste:",      "v")
        add("Select All", "selectAll:",  "a")

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Menu Bar Setup
    
    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem?.button {
            statusBarButton = button
            updateStatusBarDisplay()
            button.action = #selector(statusBarButtonClicked)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        
        setupPopover()
    }
    
    private func setupPopover() {
        popover = NSPopover()
        popover?.behavior = .transient
        // A popover is a utility surface: the fade adds ~150 ms before content is
        // readable on open and again on close. Show it instantly instead.
        popover?.animates = false
        updatePopoverContent()
    }

    private func updatePopoverContent() {
        let contentView = PopoverContentView(
            timeTrackingManager: timeTrackingManager,
            calendarManager: calendarManager,
            breakManager: breakManager,
            backupManager: backupManager,
            onStartTracking: { [weak self] project, description, mode, todoID in
                self?.startTracking(project: project, description: description, mode: mode, todoID: todoID)
            },
            onStopTracking: { [weak self] in
                self?.stopTrackingAndSave()
            },
            onStartBreak: { [weak self] in
                self?.startBreak()
                self?.popover?.performClose(nil)
            },
            onEndBreak: { [weak self] in
                self?.endBreakAndSave()
            },
            onQuit: {
                NSApplication.shared.terminate(nil)
            }
        )
        let controller = NSHostingController(rootView: contentView)
        controller.sizingOptions = [.preferredContentSize]
        popover?.contentViewController = controller

        // Build the SwiftUI tree now, while nothing is waiting on it. Left lazy,
        // the first open pays for it: ~140 ms of blank popover before content.
        _ = controller.view
        controller.view.layoutSubtreeIfNeeded()
    }
    
    // MARK: - Status Bar Display
    
    func updateStatusBarDisplay() {
        guard let button = statusBarButton else { return }

        // Set beige droplet icon (only once on first call)
        if button.image == nil {
            if let dropletImage = NSImage(systemSymbolName: "drop.fill", accessibilityDescription: "Tend") {
                let config = NSImage.SymbolConfiguration(textStyle: .caption1, scale: .large)
                let configuredImage = dropletImage.withSymbolConfiguration(config) ?? dropletImage
                configuredImage.isTemplate = true
                button.image = configuredImage
                button.appearsDisabled = false
                // Set the button's appearance to use beige tint
                if let cell = button.cell as? NSButtonCell {
                    cell.highlightsBy = []
                }
            }
        }

        // Build the new menu bar text - a running break takes precedence
        let newTitle: String
        if breakManager.isOnBreak {
            newTitle = " ☾ \(breakManager.menuBarFormattedTime)"
        } else if timeTrackingManager.isTracking {
            let taskName = timeTrackingManager.currentTaskName
            let displayName = taskName.count > 50 ? String(taskName.prefix(50)) + "…" : taskName
            newTitle = " \(displayName) \(timeTrackingManager.menuBarFormattedTime)"
        } else {
            newTitle = ""
        }

        // Only update the display if the text actually changed (reduces CPU usage)
        if newTitle != lastDisplayedMenuBarText {
            button.title = newTitle
            lastDisplayedMenuBarText = newTitle
        }
    }
    
    // MARK: - Actions
    
    @objc private func statusBarButtonClicked(_ sender: NSStatusBarButton) {
        if popover?.isShown == true {
            popover?.performClose(nil)
        } else {
            showPopover()
        }
    }

    /// Shows the popover and refreshes its data once it is visible.
    private func showPopover() {
        guard let popover = popover, let button = statusItem?.button else { return }

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        // Refresh after the popover is visible so it doesn't block rendering
        DispatchQueue.main.async {
            self.calendarManager.refreshTodaysTotal()
            self.calendarManager.refreshCurrentMonthProjects()
            self.calendarManager.refreshPersonalTodos()
        }
    }

    private func closePopoverIfShown() {
        if popover?.isShown == true {
            popover?.performClose(nil)
        }
    }

    private func startTracking(project: String, description: String, mode: SessionMode, todoID: String?) {
        // Work, personal, and breaks are mutually exclusive
        if breakManager.isOnBreak {
            endBreakAndSave()
        }

        timeTrackingManager.startTracking(project: project, description: description, mode: mode, todoID: todoID)
        popover?.performClose(nil)
        refreshUpdateTimer()
        updateStatusBarDisplay()
    }

    private func stopTrackingAndSave() {
        guard let entry = timeTrackingManager.stopTracking() else { return }

        refreshUpdateTimer()
        updateStatusBarDisplay()

        // Save to calendar on a background thread; it refreshes todaysTotalTime when done
        save(entry)
    }

    /// A personal session becomes a time slot in the personal calendar; a work
    /// session keeps feeding the billed totals.
    private func save(_ entry: (project: String, description: String, start: Date, end: Date, mode: SessionMode, todoID: String?)) {
        switch entry.mode {
        case .work:
            calendarManager.saveTimeEntry(project: entry.project, description: entry.description,
                                          start: entry.start, end: entry.end)
        case .personal:
            calendarManager.savePersonalEntry(project: entry.project, description: entry.description,
                                              start: entry.start, end: entry.end)
        }
    }

    /// Synchronous variant for the moment before sleep.
    private func saveImmediately(_ entry: (project: String, description: String, start: Date, end: Date, mode: SessionMode, todoID: String?)) {
        switch entry.mode {
        case .work:
            calendarManager.saveTimeEntryImmediately(project: entry.project, description: entry.description,
                                                     start: entry.start, end: entry.end)
        case .personal:
            calendarManager.savePersonalEntryImmediately(project: entry.project, description: entry.description,
                                                         start: entry.start, end: entry.end)
        }
    }

    // MARK: - Breaks

    /// Starts a break. Any running work session is stopped and saved first —
    /// break time is unbilled, so it must not sit inside a billed entry.
    private func startBreak() {
        if timeTrackingManager.isTracking {
            stopTrackingAndSave()
        }

        breakManager.start()
        refreshUpdateTimer()
        updateStatusBarDisplay()
    }

    private func endBreakAndSave() {
        guard let entry = breakManager.stop() else { return }

        refreshUpdateTimer()
        updateStatusBarDisplay()

        calendarManager.saveBreakEntry(start: entry.start, end: entry.end)
    }

    /// The menu bar clock ticks only while a session — work or break — is running.
    private func refreshUpdateTimer() {
        let isSessionActive = timeTrackingManager.isTracking || breakManager.isOnBreak

        if isSessionActive {
            guard updateTimer == nil else { return }
            updateTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.updateStatusBarDisplay()
            }
        } else {
            updateTimer?.invalidate()
            updateTimer = nil
        }
    }
    
    // MARK: - Calendar Access
    
    private func requestCalendarAccess() {
        Task {
            let granted = await calendarManager.requestAccess()
            await MainActor.run {
                if granted {
                    self.calendarManager.refreshCurrentMonthProjects()
                    self.calendarManager.prefetchMonthSummary()
                    // Anything a failed write left behind gets another chance
                    self.calendarManager.flushPendingEntries()
                } else {
                    self.calendarManager.showCalendarAccessAlert()
                }
            }
        }
    }
    
    // MARK: - Global Hotkeys (Command+Option+T, Command+Option+B)

    private func setupGlobalHotkey() {
        // Register Command+Option+T hotkey
        globalHotKey = HotKey(key: .t, modifiers: [.command, .option])
        globalHotKey?.keyDownHandler = { [weak self] in
            self?.handleGlobalHotkey()
        }
        reportHotkey(globalHotKey, "⌘⌥T")

        // Command+Option+B starts or ends a break
        breakHotKey = HotKey(key: .b, modifiers: [.command, .option])
        breakHotKey?.keyDownHandler = { [weak self] in
            self?.handleBreakHotkey()
        }
        reportHotkey(breakHotKey, "⌘⌥B")
    }

    /// A refused registration is otherwise silent — the shortcut simply never fires.
    private func reportHotkey(_ hotKey: HotKey?, _ name: String) {
        if hotKey?.isRegistered == true {
            print("✓ Global hotkey registered: \(name)")
        } else {
            print("❌ Global hotkey \(name) refused by the system (another app may own it)")
        }
    }

    /// ⌘⌥B toggles a break from anywhere — no popover, nothing to fill in.
    private func handleBreakHotkey() {
        DispatchQueue.main.async { [weak self] in
            self?.toggleBreak()
        }
    }

    /// Starts a break, or ends and saves the running one.
    func toggleBreak() {
        if breakManager.isOnBreak {
            endBreakAndSave()
        } else {
            startBreak()
        }
    }

    private func handleGlobalHotkey() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            if self.timeTrackingManager.isTracking {
                self.stopTrackingAndSave()
            }

            self.closePopoverIfShown()
            self.showPopover()
        }
    }

}
