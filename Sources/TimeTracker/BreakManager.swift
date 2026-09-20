//
//  BreakManager.swift
//  Tend
//
//  A break session: elapsed time, faint ambient audio with a bell every minute
//  and a distinct one every fifth minute, recorded in the break calendar on stop.
//
//  Sessions are open-ended — like the work timer they start and stop on demand.
//  Elapsed time is derived from the start date rather than accumulated ticks, so
//  suspension and sleep cannot skew it.
//

import Foundation
import AppKit
import Combine

class BreakManager: ObservableObject {
    @Published private(set) var isOnBreak = false
    @Published private(set) var startTime: Date?

    private let defaults = UserDefaults.standard
    private let startTimeKey = "Tend.breakStartTime"
    private let audio = BreakAudio()

    init() {
        observeSleepWake()
        restoreState()
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    // MARK: - Session State

    var elapsedSeconds: Int {
        guard let startTime else { return 0 }
        return max(0, Int(Date().timeIntervalSince(startTime)))
    }

    var formattedTime: String {
        TimeInterval(elapsedSeconds).formattedHourMinuteSeconds()
    }

    /// Menu bar format: MM:SS or HH:MM:SS (only shows hours if >= 1 hour)
    var menuBarFormattedTime: String {
        TimeInterval(elapsedSeconds).formattedMenuBarTime()
    }

    // MARK: - Session Control

    func start() {
        guard !isOnBreak else { return }

        let now = Date()
        startTime = now
        isOnBreak = true
        defaults.set(now, forKey: startTimeKey)
        audio.start(from: now)
        print("☾ Break started")
    }

    /// Ends the session and returns the interval to record, or nil if none was running.
    func stop() -> (start: Date, end: Date)? {
        guard isOnBreak, let start = startTime else { return nil }

        audio.stop()
        isOnBreak = false
        startTime = nil
        defaults.removeObject(forKey: startTimeKey)

        print("☾ Break ended after \(Int(Date().timeIntervalSince(start)) / 60)m")
        return (start, Date())
    }

    // MARK: - Persistence (crash recovery)

    private func restoreState() {
        guard let start = defaults.object(forKey: startTimeKey) as? Date else { return }

        startTime = start
        isOnBreak = true
        audio.start(from: start)
        print("☾ Resumed break started at \(start)")
    }

    // MARK: - Sleep / Wake

    /// The audio engine stops rendering while the machine sleeps, which would
    /// leave every scheduled bell stale — so pause and re-anchor on wake.
    private func observeSleepWake() {
        let center = NSWorkspace.shared.notificationCenter

        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.audio.pause()
        }

        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, let start = self.startTime else { return }
            self.audio.resume(from: start)
        }
    }
}
