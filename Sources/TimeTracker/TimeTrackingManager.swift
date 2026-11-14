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
    @Published private(set) var mode: SessionMode = .work
    @Published private(set) var currentTodoID: String?
    /// Set when a personal session ends, cleared once the user answers.
    @Published var justFinishedTodo: TodoCompletion?
    
    // Using Date-based calculation ensures accuracy even if the app
    // is suspended or the computer sleeps
    var elapsedSeconds: Int {
        guard let start = startTime else { return 0 }
        return Int(Date().timeIntervalSince(start))
    }
    
    var formattedTime: String {
        TimeInterval(elapsedSeconds).formattedHourMinuteSeconds()
    }

    /// Menu bar format: MM:SS or HH:MM:SS (only shows hours if >= 1 hour)
    var menuBarFormattedTime: String {
        TimeInterval(elapsedSeconds).formattedMenuBarTime()
    }
    
    // MARK: - Tracking Control

    func startTracking(project: String, description: String, mode: SessionMode = .work, todoID: String? = nil) {
        currentProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
        currentTaskName = description.trimmingCharacters(in: .whitespacesAndNewlines)
        self.mode = mode
        currentTodoID = todoID
        justFinishedTodo = nil
        startTime = Date()
        isTracking = true
        saveState()
    }

    func stopTracking() -> (project: String, description: String, start: Date, end: Date, mode: SessionMode, todoID: String?)? {
        guard isTracking, let start = startTime else { return nil }

        let result = (project: currentProject, description: currentTaskName, start: start, end: Date(),
                      mode: mode, todoID: currentTodoID)

        if mode == .personal, let todoID = currentTodoID {
            justFinishedTodo = TodoCompletion(id: todoID, title: currentProject)
        }

        // Reset state
        isTracking = false
        currentProject = ""
        currentTaskName = ""
        startTime = nil
        mode = .work
        currentTodoID = nil
        clearState()

        return result
    }
    
    // MARK: - Persistence (for crash recovery)

    private let defaults = UserDefaults.standard
    private let projectKey = "TimeTracker.currentProject"
    private let taskNameKey = "TimeTracker.currentTaskName"
    private let startTimeKey = "TimeTracker.trackingStartTime"
    private let modeKey = "TimeTracker.trackingMode"
    private let todoIDKey = "TimeTracker.trackingTodoID"

    private func saveState() {
        defaults.set(currentProject, forKey: projectKey)
        defaults.set(currentTaskName, forKey: taskNameKey)
        defaults.set(startTime, forKey: startTimeKey)
        defaults.set(mode.rawValue, forKey: modeKey)
        defaults.set(currentTodoID, forKey: todoIDKey)
    }

    private func clearState() {
        defaults.removeObject(forKey: projectKey)
        defaults.removeObject(forKey: taskNameKey)
        defaults.removeObject(forKey: startTimeKey)
        defaults.removeObject(forKey: modeKey)
        defaults.removeObject(forKey: todoIDKey)
    }

    func restoreState() {
        if let savedProject = defaults.string(forKey: projectKey),
           let savedTaskName = defaults.string(forKey: taskNameKey),
           let savedStartTime = defaults.object(forKey: startTimeKey) as? Date {
            currentProject = savedProject
            currentTaskName = savedTaskName
            startTime = savedStartTime
            mode = defaults.string(forKey: modeKey).flatMap(SessionMode.init(rawValue:)) ?? .work
            currentTodoID = defaults.string(forKey: todoIDKey)
            isTracking = true
        }
    }
}
