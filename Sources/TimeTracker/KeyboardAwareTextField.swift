//
//  KeyboardAwareTextField.swift
//  TimeTracker
//
//  NSTextField wrapper that intercepts ↑ ↓ and Tab before SwiftUI sees them,
//  enabling keyboard navigation of the project suggestion list.
//

import AppKit
import SwiftUI

// MARK: - NSTextField subclass

class NavigatingTextField: NSTextField {
    var onNavigateUp:   (() -> Void)?
    var onNavigateDown: (() -> Void)?
    var onTabKey:       (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125: onNavigateDown?()          // ↓
        case 126: onNavigateUp?()            // ↑
        case 48:  onTabKey?()                // Tab
        default:  super.keyDown(with: event)
        }
    }
}

// MARK: - SwiftUI wrapper

struct KeyboardAwareTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String   = ""
    var autoFocus: Bool       = false
    var onNavigateUp:    () -> Void = {}
    var onNavigateDown:  () -> Void = {}
    var onTabKey:        () -> Void = {}
    var onSubmit:        () -> Void = {}
    var onFocusChange:   (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NavigatingTextField {
        let field = NavigatingTextField()
        field.delegate          = context.coordinator
        field.placeholderString = placeholder
        field.bezelStyle        = .roundedBezel
        field.focusRingType     = .default
        field.font              = .systemFont(ofSize: NSFont.systemFontSize(for: .regular))

        if autoFocus {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                field.window?.makeFirstResponder(field)
            }
        }
        return field
    }

    func updateNSView(_ field: NavigatingTextField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
        field.onNavigateUp   = onNavigateUp
        field.onNavigateDown = onNavigateDown
        field.onTabKey       = onTabKey
        context.coordinator.parent = self
    }

    // MARK: Coordinator

    class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: KeyboardAwareTextField
        init(_ parent: KeyboardAwareTextField) { self.parent = parent }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidBeginEditing(_ obj: Notification) { parent.onFocusChange(true) }
        func controlTextDidEndEditing(_ obj: Notification)   { parent.onFocusChange(false) }

        func control(_ control: NSControl, textView: NSTextView,
                     doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) {
                parent.onSubmit()
                return true
            }
            return false
        }
    }
}
