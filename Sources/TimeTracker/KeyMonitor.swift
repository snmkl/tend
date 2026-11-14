//
//  KeyMonitor.swift
//  Tend
//
//  Returnless number-key selection: a local monitor sees key-down events before
//  they reach the focused field editor, so "1" can pick the first row instead of
//  being typed into the filter field.
//

import AppKit

final class KeyMonitor: ObservableObject {
    /// Return `true` to swallow the event.
    var onKey: ((NSEvent) -> Bool)?
    private var monitor: Any?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            (self?.onKey?(event) ?? false) ? nil : event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit { stop() }

    /// Index of a bare digit key (`1`–`9`), or nil with any modifier held.
    static func digit(_ event: NSEvent) -> Int? {
        digitValue(event).map { $0 - 1 }
    }

    /// Value of a bare number key (`0`–`9`).
    static func number(_ event: NSEvent) -> Int? {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              let chars = event.charactersIgnoringModifiers,
              chars.count == 1,
              let value = Int(chars), (0...9).contains(value)
        else { return nil }
        return value
    }

    /// Value of a bare digit key (`1`–`9`).
    static func digitValue(_ event: NSEvent) -> Int? {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              let chars = event.charactersIgnoringModifiers,
              chars.count == 1,
              let value = Int(chars), value >= 1, value <= 9
        else { return nil }
        return value
    }
}
