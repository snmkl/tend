//
//  TimeTrackingManager.swift
//  TimeTracker
//
//  Manages the current tracking session, including task name,
//  start time, and elapsed time calculation.
//

import Foundation
import Combine

class TimeTrackingManager: ObservableObject {
    @Published private(set) var isTracking = false
    @Published private(set) var currentProject: String = ""
    @Published private(set) var currentTaskName: String = ""
    @Published private(set) var startTime: Date?
    
    // Using Date-based calculation ensures accuracy even if the app
    // is suspended or the computer sleeps
    var elapsedSeconds: Int {
        guard let start = startTime else { return 0 }
        return Int(Date().timeIntervalSince(start))
    }
    
    var formattedTime: String {
        let seconds = elapsedSeconds
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, secs)
    }

    /// Menu bar format: MM:SS or HH:MM:SS (only shows hours if >= 1 hour)
    var menuBarFormattedTime: String {
        let seconds = elapsedSeconds
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60

        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, secs)
        } else {
            return String(format: "%02d:%02d", minutes, secs)
        }
    }
    
    // MARK: - Tracking Control

    func startTracking(project: String, description: String) {
        currentProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
        currentTaskName = description.trimmingCharacters(in: .whitespacesAndNewlines)
        startTime = Date()
        isTracking = true
        saveState()
    }

    func stopTracking() -> (project: String, description: String, start: Date, end: Date)? {
        guard isTracking, let start = startTime else { return nil }

        let result = (project: currentProject, description: currentTaskName, start: start, end: Date())

        // Reset state
        isTracking = false
        currentProject = ""
        currentTaskName = ""
        startTime = nil
        clearState()

        return result
    }
    
    // MARK: - Persistence (for crash recovery)

    private let defaults = UserDefaults.standard
    private let projectKey = "TimeTracker.currentProject"
    private let taskNameKey = "TimeTracker.currentTaskName"
    private let startTimeKey = "TimeTracker.trackingStartTime"

    private func saveState() {
        defaults.set(currentProject, forKey: projectKey)
        defaults.set(currentTaskName, forKey: taskNameKey)
        defaults.set(startTime, forKey: startTimeKey)
    }

    private func clearState() {
        defaults.removeObject(forKey: projectKey)
        defaults.removeObject(forKey: taskNameKey)
        defaults.removeObject(forKey: startTimeKey)
    }

    func restoreState() {
        if let savedProject = defaults.string(forKey: projectKey),
           let savedTaskName = defaults.string(forKey: taskNameKey),
           let savedStartTime = defaults.object(forKey: startTimeKey) as? Date {
            currentProject = savedProject
            currentTaskName = savedTaskName
            startTime = savedStartTime
            isTracking = true
        }
    }
}
