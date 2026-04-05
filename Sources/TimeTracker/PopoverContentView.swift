//
//  PopoverContentView.swift
//  Tend
//
//  The main view displayed in the popover when clicking the menu bar item.
//  Shows either the start tracking form or the current tracking status.
//

import SwiftUI

// MARK: - Tend Color Palette
//
// Rules:
//  • Never apply .opacity() to text colors — pick the right semantic color.
//  • Use tendActive (green) exclusively for live-tracking state.
//  • tendBilling (amber) is for monetary amounts only.

extension Color {
    // Background
    static let tendBeige = Color(red: 0.957, green: 0.949, blue: 0.937)   // #F4F2EF warm off-white

    // Text hierarchy
    static let tendDark      = Color(red: 0.102, green: 0.090, blue: 0.078) // #1A1714  primary
    static let tendSecondary = Color(red: 0.420, green: 0.392, blue: 0.376) // #6B6460  secondary
    static let tendTertiary  = Color(red: 0.620, green: 0.596, blue: 0.580) // #9E9894  tertiary / past data

    // Accents
    static let tendBrown  = Color(red: 0.420, green: 0.310, blue: 0.196)    // #6B4F32  numbers & CTA buttons
    static let tendActive = Color(red: 0.157, green: 0.655, blue: 0.271)    // #28A745  live tracking
    static let tendGold   = Color(red: 0.769, green: 0.498, blue: 0.090)    // #C47F17  billing amounts
}

struct PopoverContentView: View {
    @ObservedObject var timeTrackingManager: TimeTrackingManager
    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var projectHistory: ProjectHistoryManager
    let backupManager: BackupManager?

    let onStartTracking: (String, String) -> Void
    let onStopTracking: () -> Void
    let onQuit: () -> Void

    @State private var showProjectManager = false

    var body: some View {
        VStack(spacing: 0) {
            TodayStatsView(
                calendarManager: calendarManager,
                timeTrackingManager: timeTrackingManager
            )

            divider.padding(.vertical, 10)

            WeeklySummaryView(calendarManager: calendarManager)

            divider.padding(.vertical, 10)

            if timeTrackingManager.isTracking {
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
                Button(action: { showProjectManager = true }) {
                    Image(systemName: "gearshape")
                        .foregroundColor(.tendTertiary)
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .help("Manage Projects  ⌘,")
                .keyboardShortcut(",", modifiers: .command)

                Spacer()

                Button(action: onQuit) {
                    Text("Quit")
                        .foregroundColor(.tendTertiary)
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("q", modifiers: .command)
            }
            .padding(.top, 10)
        }
        .padding(14)
        .frame(width: 320)
        .background(Color.tendBeige)
        .sheet(isPresented: $showProjectManager) {
            ProjectManagerView(calendarManager: calendarManager, backupManager: backupManager)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.tendTertiary.opacity(0.35))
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
            Text(timeTrackingManager.currentProject)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.tendSecondary)
                .lineLimit(1)

            Text(timeTrackingManager.currentTaskName)
                .font(.subheadline)
                .fontWeight(.medium)
                .lineLimit(2)
                .foregroundColor(.tendDark)

            Text(displayTime)
                .font(.system(size: 34, weight: .light, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .center)
                .foregroundColor(.tendActive)
                .padding(.vertical, 4)

            Button(action: onStopTracking) {
                HStack(spacing: 5) {
                    Image(systemName: "stop.fill")
                    Text("Stop & Save")
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.tendBrown)
            .controlSize(.regular)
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

// MARK: - Today Stats View

struct TodayStatsView: View {
    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var timeTrackingManager: TimeTrackingManager

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("TODAY")
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.5)
                .foregroundColor(.tendTertiary)

            HStack(alignment: .lastTextBaseline) {
                Text(formatDuration(calendarManager.todaysTotalTime))
                    .font(.system(size: 30, weight: .semibold, design: .monospaced))
                    .foregroundColor(.tendBrown)

                Spacer()

                if timeTrackingManager.isTracking, let current = currentSessionTime {
                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(Color.tendActive)
                                .frame(width: 6, height: 6)
                            Text("+\(formatDuration(current))")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.tendActive)
                        }
                        Text("→ \(formatDuration(projectedTotal))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.tendSecondary)
                    }
                }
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
