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
    static let bTextDim   = Color(white: 0.72)

    // Accent (live tracking only)
    static let bRed       = Color(red: 1.0, green: 0.22, blue: 0.22)

    // Accent (break sessions)
    static let bCalm      = Color(red: 0.55, green: 0.78, blue: 0.68)

    // UI chrome
    static let bBorder    = Color(white: 0.36)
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

enum ContentTab { case month, year }

struct PopoverContentView: View {
    @ObservedObject var timeTrackingManager: TimeTrackingManager
    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var projectHistory: ProjectHistoryManager
    @ObservedObject var breakManager: BreakManager
    let backupManager: BackupManager?

    let onStartTracking: (String, String) -> Void
    let onStopTracking: () -> Void
    let onStartBreak: () -> Void
    let onEndBreak: () -> Void
    let onQuit: () -> Void

    @State private var showProjectManager = false
    @State private var activeTab: ContentTab = .month

    var body: some View {
        VStack(spacing: 0) {
            TodayStatsView(
                calendarManager: calendarManager,
                timeTrackingManager: timeTrackingManager
            )

            divider.padding(.vertical, 10)

            // Tab switcher
            HStack(spacing: 0) {
                Button(action: { activeTab = .month }) {
                    Text(activeTab == .month ? "[MONTH]" : " MONTH ")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(activeTab == .month ? .bText : .bTextDim)
                }
                .buttonStyle(.plain)

                Text("/")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.bBorder)

                Button(action: { activeTab = .year }) {
                    Text(activeTab == .year ? "[YEAR]" : " YEAR ")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(activeTab == .year ? .bText : .bTextDim)
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.bottom, 8)

            if activeTab == .month {
                WeeklySummaryView(calendarManager: calendarManager)
            } else {
                YearView(calendarManager: calendarManager)
            }

            divider.padding(.vertical, 10)

            if breakManager.isOnBreak {
                BreakStatusView(
                    breakManager: breakManager,
                    onEndBreak: onEndBreak
                )
            } else if timeTrackingManager.isTracking {
                TrackingStatusView(
                    timeTrackingManager: timeTrackingManager,
                    onStopTracking: onStopTracking
                )
            } else {
                ProjectInputView(
                    calendarManager: calendarManager,
                    projectHistory: projectHistory,
                    onStartTracking: onStartTracking
                )
            }

            HStack {
                if !breakManager.isOnBreak {
                    Button(action: onStartBreak) {
                        Text("[break]")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.bTextDim)
                    }
                    .buttonStyle(.plain)
                    .help("Start a break  ⌘⌥B")
                    .keyboardShortcut("b", modifiers: .command)
                }

                Button(action: { showProjectManager = true }) {
                    Text("[settings]")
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
            .padding(.top, 10)
        }
        .padding(18)
        .frame(width: 360)
        .background(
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
        )
        .sheet(isPresented: $showProjectManager) {
            ProjectManagerView(calendarManager: calendarManager, backupManager: backupManager)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.bBorder)
            .frame(height: 1)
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
            Text(timeTrackingManager.currentProject.uppercased())
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundColor(.bTextDim)
                .lineLimit(1)

            Text(timeTrackingManager.currentTaskName)
                .font(.system(size: 15, design: .monospaced))
                .lineLimit(2)
                .foregroundColor(.bText)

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

// MARK: - Today Stats View

struct TodayStatsView: View {
    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var timeTrackingManager: TimeTrackingManager

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("TODAY")
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundColor(.bTextDim)
            Text(formatDuration(calendarManager.todaysTotalTime))
                .font(.system(size: 14, weight: .regular, design: .monospaced))
                .foregroundColor(.bText)

            if calendarManager.todaysBreakTime > 0 {
                Text("☾ \(formatDuration(calendarManager.todaysBreakTime))")
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(.bTextDim)
            }

            Spacer()

            if timeTrackingManager.isTracking, let current = currentSessionTime {
                Text("+\(formatDuration(current))")
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(.bRed)
                Text("→ \(formatDuration(projectedTotal))")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.bTextDim)
            }
        }
    }

    private var currentSessionTime: TimeInterval? {
        guard timeTrackingManager.isTracking else { return nil }
        return TimeInterval(timeTrackingManager.elapsedSeconds)
    }

    private var projectedTotal: TimeInterval {
        calendarManager.todaysTotalTime + (currentSessionTime ?? 0)
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let totalMinutes = Int(interval) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}
