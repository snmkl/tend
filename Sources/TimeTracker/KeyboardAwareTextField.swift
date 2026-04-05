//
//  KeyboardAwareTextField.swift
//  TimeTracker
//
//  NSTextField wrapper that intercepts ↑ ↓ Tab and Return through the
//  NSTextFieldDelegate's doCommandBy: hook — the only path that fires
//  while the field editor is active.
//

import AppKit
import SwiftUI

// MARK: - SwiftUI wrapper

struct KeyboardAwareTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder:   String       = ""
    var autoFocus:     Bool         = false
    var onNavigateUp:  () -> Void   = {}
    var onNavigateDown: () -> Void  = {}
    var onTabKey:      () -> Void   = {}
    var onSubmit:      () -> Void   = {}
    var onFocusChange: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.delegate          = context.coordinator
        field.placeholderString = placeholder
        field.bezelStyle        = .roundedBezel
        field.focusRingType     = .default
        field.font              = .systemFont(ofSize: NSFont.systemFontSize(for: .regular))
        // Always light — popover background is always tendBeige
        field.appearance        = NSAppearance(named: .aqua)
        field.textColor         = .black

        if autoFocus {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                field.window?.makeFirstResponder(field)
            }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
        field.textColor         = .black
        context.coordinator.parent = self
    }

    // MARK: - Coordinator

    class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: KeyboardAwareTextField
        init(_ parent: KeyboardAwareTextField) { self.parent = parent }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidBeginEditing(_ obj: Notification) { parent.onFocusChange(true) }
        func controlTextDidEndEditing(_ obj: Notification)   { parent.onFocusChange(false) }

        // This is the correct interception point — fires while field editor is active
        func control(_ control: NSControl, textView: NSTextView,
                     doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)):
                parent.onNavigateUp()
                return true
            case #selector(NSResponder.moveDown(_:)):
                parent.onNavigateDown()
                return true
            case #selector(NSResponder.insertTab(_:)):
                parent.onTabKey()
                return true
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit()
                return true
            default:
                return false
            }
        }
    }
}
