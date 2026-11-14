//
//  PopoverContentView.swift
//  Tend
//

import SwiftUI
import AppKit

// MARK: - Brutalist Color Palette (dark)

extension Color {
    // Text
    static let bText      = Color.white
    static let bTextDim   = Color(white: 0.80)

    // Accent (live tracking only)
    static let bRed       = Color(red: 1.0, green: 0.22, blue: 0.22)

    // Accent (break sessions)
    static let bCalm      = Color(red: 0.55, green: 0.78, blue: 0.68)

    // UI chrome
    static let bBorder    = Color(white: 0.44)
    static let bInputBg   = Color(white: 0.14)

    // Background gradient stops  #3A4A43 → #3A494A → #3A414A
    static let bGradTop    = Color(red: 58/255, green: 74/255, blue: 67/255)
    static let bGradMid    = Color(red: 58/255, green: 73/255, blue: 74/255)
    static let bGradBottom = Color(red: 58/255, green: 65/255, blue: 74/255)
}

// MARK: - Grain overlay

struct GrainOverlay: View {
    private static let image: NSImage = makeGrainImage()

    var body: some View {
        Image(nsImage: Self.image)
            .resizable(resizingMode: .tile)
    }

    private static func makeGrainImage() -> NSImage {
        let side = 256
        let bytesPerRow = side * 4
        var pixels = [UInt8](repeating: 0, count: side * side * 4)

        // Deterministic LCG noise — no randomness per render
        var seed: UInt32 = 0xDEADBEEF
        func next() -> UInt8 {
            seed = seed &* 1664525 &+ 1013904223
            return UInt8(seed >> 24)
        }

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let v = next()
            let a = next() & 0x28   // max alpha ~40 → subtle grain
            pixels[i]     = v
            pixels[i + 1] = v
            pixels[i + 2] = v
            pixels[i + 3] = a
        }

        guard
            let provider = CGDataProvider(data: Data(pixels) as CFData),
            let cgImg = CGImage(
                width: side, height: side,
                bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil, shouldInterpolate: false,
                intent: .defaultIntent)
        else { return NSImage() }

        return NSImage(cgImage: cgImg, size: CGSize(width: side, height: side))
    }
}

// MARK: - Popover root

/// What the popover shows when no session is running. Opening the popover always
/// lands here, so work vs. personal is an explicit first choice.
enum EntryMode { case choose, work, personal }

struct PopoverContentView: View {
    @ObservedObject var timeTrackingManager: TimeTrackingManager
    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var breakManager: BreakManager
    let backupManager: BackupManager?

    let onStartTracking: (String, String, SessionMode, String?) -> Void
    let onStopTracking: () -> Void
    let onStartBreak: () -> Void
    let onEndBreak: () -> Void
    let onQuit: () -> Void

    @State private var showSettings = false
    @State private var showStats = false
    @State private var entryMode: EntryMode = .choose
    /// Set while a subview is taking raw keystrokes, so number/Esc shortcuts back off.
    @State private var capturingKeys = false
    @StateObject private var keys = KeyMonitor()

    private var homeContent: some View {
        VStack(spacing: 0) {
            DaySummaryView(calendarManager: calendarManager)

            divider.padding(.vertical, 8)

            if breakManager.isOnBreak {
                BreakStatusView(
                    breakManager: breakManager,
                    onEndBreak: onEndBreak
                )
            } else if let done = timeTrackingManager.justFinishedTodo {
                TodoCompletionView(
                    todo: done,
                    onRemove: { removeFinishedTodo(done) },
                    onKeep: { timeTrackingManager.justFinishedTodo = nil }
                )
            } else if timeTrackingManager.isTracking {
                TrackingStatusView(
                    timeTrackingManager: timeTrackingManager,
                    onStopTracking: onStopTracking
                )
            } else {
                switch entryMode {
                case .choose:
                    ModeChoiceView(
                        onChoose: { mode in
                            entryMode = mode
                            if mode == .personal { calendarManager.refreshPersonalTodos() }
                        },
                        onStats: { showStats = true },
                        onBreak: onStartBreak
                    )
                case .work:
                    ProjectInputView(
                        calendarManager: calendarManager,
                        onStartTracking: { project, description in
                            onStartTracking(project, description, .work, nil)
                        },
                        onBack: { entryMode = .choose }
                    )
                case .personal:
                    PersonalTodoView(
                        calendarManager: calendarManager,
                        capturingKeys: $capturingKeys,
                        onStartTracking: { todo, description, todoID in
                            onStartTracking(todo, description, .personal, todoID)
                        },
                        onBack: { entryMode = .choose }
                    )
                }
            }

            HStack {
                Button(action: { showSettings = true }) {
                    Text("settings")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
                .buttonStyle(.plain)
                .help("Manage Projects  ⌘,")
                .keyboardShortcut(",", modifiers: .command)

                if !calendarManager.pendingEntries.isEmpty {
                    Text("[! \(calendarManager.pendingEntries.count) unsaved]")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.bRed)
                        .help("These sessions could not be written to your calendar yet. Tend keeps retrying and will save them automatically.")
                }

                Spacer()

                Button(action: onQuit) {
                    Text("quit")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("q", modifiers: .command)
            }
            .padding(.top, 8)
        }
        .padding(18)
        .frame(width: 360)
        .background(popoverBackground)
    }

    var body: some View {
        Group {
            if showStats {
                StatsPageView(calendarManager: calendarManager,
                              onBack: {
                                  showStats = false
                                  entryMode = .choose
                              })
                    .padding(18)
                    .frame(width: 360)
                    .background(popoverBackground)
            } else if showSettings {
                ProjectSettingsPage(calendarManager: calendarManager,
                                    backupManager: backupManager,
                                    onBack: { showSettings = false })
                    .padding(18)
                    .frame(width: 360)
                    .background(popoverBackground)
            } else {
                homeContent
            }
        }
        .onAppear {
            entryMode = .choose
            keys.onKey = handleKey
            keys.start()
        }
        .onDisappear { keys.stop() }
        .onChange(of: timeTrackingManager.isTracking) { tracking in
            // A finished session returns the popover to the work/personal choice
            if !tracking { entryMode = .choose }
        }
    }

    /// 1 removes the todo from the calendar; the tracked slot stays.
    private func removeFinishedTodo(_ done: TodoCompletion) {
        timeTrackingManager.justFinishedTodo = nil
        Task {
            _ = await calendarManager.deletePersonalTodo(id: done.id)
            calendarManager.refreshPersonalTodos()
        }
    }

    private var popoverBackground: some View {
        ZStack {
            LinearGradient(
                colors: [.bGradTop, .bGradMid, .bGradBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            GrainOverlay()
                .blendMode(.overlay)
                .opacity(0.45)
        }
        .ignoresSafeArea()
    }

    /// Number keys pick the mode without a Return press; Esc walks back.
    private func handleKey(_ event: NSEvent) -> Bool {
        if capturingKeys { return false }

        if let done = timeTrackingManager.justFinishedTodo {
            guard let idx = KeyMonitor.digit(event) else { return false }
            switch idx {
            case 0: removeFinishedTodo(done); return true
            case 1: timeTrackingManager.justFinishedTodo = nil; return true
            default: return false
            }
        }

        if showStats || showSettings {
            guard event.keyCode == 53 else { return false }   // Esc
            showStats = false
            showSettings = false
            entryMode = .choose
            return true
        }

        switch entryMode {
        case .choose:
            guard let idx = KeyMonitor.digit(event) else { return false }
            switch idx {
            case 0: entryMode = .work
            case 1:
                entryMode = .personal
                calendarManager.refreshPersonalTodos()
            case 2: showStats = true
            case 3: onStartBreak()
            default: return false
            }
            return true
        case .work, .personal:
            // Esc is handled by the editor itself (clear selection, then back)
            return false
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.bBorder)
            .frame(height: 1)
    }
}

// MARK: - Todo Completion View

struct TodoCompletionView: View {
    let todo: TodoCompletion
    let onRemove: () -> Void
    let onKeep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("FINISHED?")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.bTextDim)

            Text(todo.title)
                .font(.system(size: 14, design: .monospaced))
                .foregroundColor(.bText)
                .lineLimit(2)

            HStack(spacing: 8) {
                choiceButton("1", "REMOVE", action: onRemove)
                choiceButton("2", "KEEP", action: onKeep)
            }

        }
    }

    private func choiceButton(_ key: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(key)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(.black)
                    .frame(width: 20, height: 20)
                    .background(Color.white)
                Text(title)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bText)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Mode Choice View

struct ModeChoiceView: View {
    let onChoose: (EntryMode) -> Void
    let onStats: () -> Void
    let onBreak: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            column("1", "WORK", action: { onChoose(.work) })
            column("2", "PERSONAL", action: { onChoose(.personal) })
            column("3", "STATS", action: onStats)
            column("4", "BREAK", action: onBreak)
        }
    }

    private func column(_ key: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(key)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(.bText)
                Text(title)
                    .font(.system(size: 11, design: .monospaced))
                    .tracking(0.5)
                    .foregroundColor(.bTextDim)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tracking Status View

struct TrackingStatusView: View {
    @ObservedObject var timeTrackingManager: TimeTrackingManager
    let onStopTracking: () -> Void

    @State private var timer: Timer?
    @State private var displayTime: String = "00:00:00"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(timeTrackingManager.mode.label) · \(timeTrackingManager.currentProject.uppercased())")
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .tracking(1)
                .foregroundColor(.bTextDim)
                .lineLimit(1)

            if !timeTrackingManager.currentTaskName.isEmpty {
                Text(timeTrackingManager.currentTaskName)
                    .font(.system(size: 15, design: .monospaced))
                    .lineLimit(2)
                    .foregroundColor(.bText)
            }

            Text(displayTime)
                .font(.system(size: 40, weight: .regular, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .center)
                .foregroundColor(.bRed)
                .padding(.vertical, 6)

            Button(action: onStopTracking) {
                ZStack {
                    Rectangle().fill(Color.white)
                    Text("STOP & SAVE")
                        .font(.system(size: 14, weight: .regular, design: .monospaced))
                        .foregroundColor(.black)
                }
                .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Stop & Save  ⌘↩")
        }
        .onAppear { startDisplayTimer() }
        .onDisappear { timer?.invalidate() }
    }

    private func startDisplayTimer() {
        updateDisplayTime()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            updateDisplayTime()
        }
    }

    private func updateDisplayTime() {
        displayTime = timeTrackingManager.formattedTime
    }
}

// MARK: - Break Status View

struct BreakStatusView: View {
    @ObservedObject var breakManager: BreakManager
    let onEndBreak: () -> Void

    @State private var timer: Timer?
    @State private var displayTime: String = "00:00:00"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("BREAK")
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundColor(.bTextDim)
                .lineLimit(1)

            Text("bell every minute · lower bell every fifth")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.bText)
                .lineLimit(1)

            Text(displayTime)
                .font(.system(size: 40, weight: .regular, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .center)
                .foregroundColor(.bCalm)
                .padding(.vertical, 6)

            Button(action: onEndBreak) {
                ZStack {
                    Rectangle().fill(Color.white)
                    Text("END BREAK")
                        .font(.system(size: 14, weight: .regular, design: .monospaced))
                        .foregroundColor(.black)
                }
                .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .help("End Break  ⌘↩")
        }
        .onAppear { startDisplayTimer() }
        .onDisappear { timer?.invalidate() }
    }

    private func startDisplayTimer() {
        updateDisplayTime()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            updateDisplayTime()
        }
    }

    private func updateDisplayTime() {
        displayTime = breakManager.formattedTime
    }
}
