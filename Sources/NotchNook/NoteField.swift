import SwiftUI
import AppKit

/// Plain AppKit text field for the daily note. (SwiftUI's TextField needs @FocusState to
/// grab focus, and SwiftUI property-wrapper macros don't build with the Command Line Tools.)
/// Return saves, Escape cancels.
struct NoteField: NSViewRepresentable {
    @Binding var text: String
    var onCommit: () -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont(name: "Noteworthy-Bold", size: 13) ?? .systemFont(ofSize: 12)
        field.textColor = NSColor(srgbRed: 0x4A / 255, green: 0x36 / 255, blue: 0x28 / 255, alpha: 1)
        field.placeholderString = "a note for today…"
        field.usesSingleLineMode = false
        field.lineBreakMode = .byWordWrapping
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.maximumNumberOfLines = 3
        field.stringValue = text
        field.delegate = context.coordinator
        // Take the keyboard once we're in the panel. The panel is non-activating, so the
        // app you were in stays frontmost.
        DispatchQueue.main.async {
            field.window?.makeKey()
            field.window?.makeFirstResponder(field)
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NoteField

        init(parent: NoteField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onCommit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            default:
                return false
            }
        }
    }
}
