//
//  BackupManager.swift
//  TimeTracker
//
//  Handles automatic daily CSV backups of all time entries.
//

import Foundation

class BackupManager {
    private let calendarManager: CalendarManager
    private let defaults = UserDefaults.standard
    private let lastBackupKey = "Tend.lastBackupDate"

    private var backupFolderURL: URL {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documentsURL.appendingPathComponent("Tend Backups", isDirectory: true)
    }

    init(calendarManager: CalendarManager) {
        self.calendarManager = calendarManager
    }

    /// Performs a backup in the background if it's been more than 24 hours since the last one
    func performDailyBackupIfNeeded() {
        guard shouldPerformBackup() else { return }
        Task.detached(priority: .background) { [weak self] in
            _ = await self?.performBackup()
        }
    }

    /// Forces an immediate backup in the background. Returns success/failure on the caller's context.
    @discardableResult
    func performBackup() async -> Bool {
        guard calendarManager.hasAccess else {
            print("⚠️ No calendar access - cannot perform backup")
            return false
        }

        let entries = await getAllEntries()
        guard !entries.isEmpty else {
            print("ℹ️ No entries to backup")
            return false
        }

        let csv = await generateCSV(from: entries)

        do {
            try FileManager.default.createDirectory(at: backupFolderURL, withIntermediateDirectories: true)
        } catch {
            print("❌ Failed to create backup folder: \(error)")
            return false
        }

        let filename = "tend-backup-\(todayDateString()).csv"
        let fileURL = backupFolderURL.appendingPathComponent(filename)

        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            defaults.set(Date(), forKey: lastBackupKey)
            cleanupOldBackups()
            print("✓ Backup saved: \(fileURL.path) (\(entries.count) entries)")
            return true
        } catch {
            print("❌ Failed to write backup: \(error)")
            return false
        }
    }

    /// Removes backup files older than 90 days to prevent accumulation
    private func cleanupOldBackups() {
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(at: backupFolderURL, includingPropertiesForKeys: [.creationDateKey]) else {
            return
        }

        let ninetyDaysAgo = Calendar.current.date(byAdding: .day, value: -90, to: Date())!

        for fileURL in files where fileURL.pathExtension == "csv" {
            guard let attributes = try? fileManager.attributesOfItem(atPath: fileURL.path),
                  let creationDate = attributes[.creationDate] as? Date else {
                continue
            }

            if creationDate < ninetyDaysAgo {
                try? fileManager.removeItem(at: fileURL)
                print("🗑️ Cleaned up old backup: \(fileURL.lastPathComponent)")
            }
        }
    }

    // MARK: - Private Helpers

    private func shouldPerformBackup() -> Bool {
        guard let lastBackup = defaults.object(forKey: lastBackupKey) as? Date else {
            return true
        }
        return Date().timeIntervalSince(lastBackup) / 3600 >= 24
    }

    /// All entries from the last two years, oldest first.
    private func getAllEntries() async -> [TimeEntry] {
        let now = Date()
        let twoYearsAgo = Calendar.current.date(byAdding: .year, value: -2, to: now)!

        return await calendarManager.entries(from: twoYearsAgo, to: now)
            .sorted { $0.startDate < $1.startDate }
    }

    private func generateCSV(from entries: [TimeEntry]) async -> String {
        var csv = "Start,End,Project,Description,Duration (min),Rounded (min),Rate (€/hr),Billed (€)\n"

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"

        // Cache MonthConfig lookups by month key — avoids one EventKit query per entry
        var configCache: [String: MonthConfig?] = [:]

        for entry in entries {
            let start = dateFormatter.string(from: entry.startDate)
            let end = dateFormatter.string(from: entry.endDate)
            let project = escapeCSV(entry.project)
            let description = escapeCSV(entry.description)
            let durationMin = Int(entry.duration / 60)
            let roundedMin = Int(entry.roundedDuration / 60)

            let key = monthKey(for: entry.startDate)
            if !configCache.keys.contains(key) {
                configCache[key] = await calendarManager.loadMonthConfig(for: entry.startDate)
            }

            let rate = configCache[key]??.projects.first { $0.name == entry.project }?.hourlyRate
            let rateStr = rate.map { String(format: "%.2f", $0) } ?? ""
            let billed: String
            if let r = rate {
                billed = String(format: "%.2f", (entry.roundedDuration / 3600) * r)
            } else {
                billed = ""
            }

            csv += "\(start),\(end),\(project),\(description),\(durationMin),\(roundedMin),\(rateStr),\(billed)\n"
        }

        return csv
    }

    private func monthKey(for date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return "\(c.year!)-\(c.month!)"
    }

    private func escapeCSV(_ string: String) -> String {
        if string.contains(",") || string.contains("\"") || string.contains("\n") {
            return "\"\(string.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return string
    }

    private func todayDateString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
