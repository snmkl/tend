//
//  PopoverContentView.swift
//  Tend
//
//  The main view displayed in the popover when clicking the menu bar item.
//  Shows either the start tracking form or the current tracking status.
//

import SwiftUI

// MARK: - Tend Color Palette

extension Color {
    static let tendBrown = Color(red: 0.42, green: 0.37, blue: 0.31)      // #6B5D4F
    static let tendBeige = Color(red: 0.88, green: 0.86, blue: 0.82)      // More earthy, darker beige
    static let tendGreen = Color(red: 0.48, green: 0.61, blue: 0.46)      // #7A9B76
    static let tendDark = Color(red: 0.24, green: 0.21, blue: 0.18)       // #3E352E
    static let tendGold = Color(red: 0.72, green: 0.58, blue: 0.42)       // #B8956A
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
            .padding(.bottom, 6)

            WeeklySummaryView(calendarManager: calendarManager)
                .padding(.bottom, 6)

            Divider()
                .overlay(Color.tendBrown.opacity(0.2))
                .padding(.bottom, 6)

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

            // Footer with gear and quit buttons
            HStack(spacing: 8) {
                Button(action: { showProjectManager = true }) {
                    Image(systemName: "gearshape")
                        .foregroundColor(.tendDark.opacity(0.5))
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
                .help("Manage Projects")

                Spacer()

                Button(action: onQuit) {
                    Text("Quit")
                        .foregroundColor(.tendDark.opacity(0.6))
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(width: 280)
        .background(Color.tendBeige)
        .sheet(isPresented: $showProjectManager) {
            ProjectManagerView(calendarManager: calendarManager, backupManager: backupManager)
        }
    }
}

// MARK: - Tracking Status View

struct TrackingStatusView: View {
    @ObservedObject var timeTrackingManager: TimeTrackingManager
    let onStopTracking: () -> Void

    // Timer to update the display every second
    @State private var timer: Timer?
    @State private var displayTime: String = "00:00:00"

    var body: some View {
        VStack(spacing: 8) {
            // Project name (smaller, muted)
            Text(timeTrackingManager.currentProject)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundColor(.tendBrown.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)

            // Description (larger, prominent)
            Text(timeTrackingManager.currentTaskName)
                .font(.headline)
                .fontWeight(.medium)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundColor(.tendDark)

            // Timer display
            Text(displayTime)
                .font(.system(size: 28, weight: .light, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 2)
                .foregroundColor(.tendBrown)

            // Stop button
            Button(action: onStopTracking) {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                    Text("Stop & Save")
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.tendGold)
            .controlSize(.regular)
        }
        .onAppear {
            startDisplayTimer()
        }
        .onDisappear {
            timer?.invalidate()
        }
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
            HStack(spacing: 6) {
                Text("Today")
                    .font(.callout)
                    .foregroundColor(.tendDark.opacity(0.7))
                Spacer()
                Text(formatDuration(calendarManager.todaysTotalTime))
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                    .foregroundColor(.tendBrown)
            }

            if timeTrackingManager.isTracking, let currentTime = currentSessionTime {
                HStack {
                    Spacer()
                    Text("+\(formatDuration(currentTime))")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.tendGold)

                    Text("→")
                        .font(.caption)
                        .foregroundColor(.tendDark.opacity(0.4))

                    Text(formatDuration(projectedTotal))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.tendBrown)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.5))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.tendBrown.opacity(0.1), lineWidth: 1)
        )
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
