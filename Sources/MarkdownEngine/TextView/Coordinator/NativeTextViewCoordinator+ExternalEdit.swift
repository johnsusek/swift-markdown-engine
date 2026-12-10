//
//  NativeTextViewCoordinator+ExternalEdit.swift
//  MarkdownEngine
//
//  A change to the `text` binding from outside the editor, applied as one
//  undoable edit instead of a document rebuild (`externalEditUndoName`).
//

import AppKit

extension NativeTextViewCoordinator {

    /// Replaces only the span between the longest common prefix and suffix, so
    /// the rest of the document keeps its styling, layout and the caret. Compared
    /// by Unicode scalar: `String` equality would call canonically equivalent text
    /// unchanged and leave the old bytes in the editor. False when the document
    /// must be rebuilt instead: a wiki link with an id on either side, or a view
    /// that refuses the edit.
    func applyExternalEdit(_ text: String, named undoName: String, to textView: NSTextView) -> Bool {
        let current = textView.string
        if !configuration.rawSourceMode {
            guard current == lastSyncedText,
                  WikiLinkService.makeDisplayState(from: text).display == text else { return false }
        }

        let oldScalars = Array(current.unicodeScalars)
        let newScalars = Array(text.unicodeScalars)
        let prefix = zip(oldScalars, newScalars).prefix { $0 == $1 }.count
        let suffix = zip(oldScalars[prefix...].reversed(), newScalars[prefix...].reversed()).prefix { $0 == $1 }.count
        let utf16Length = { (scalars: ArraySlice<Unicode.Scalar>) in scalars.reduce(0) { $0 + $1.utf16.count } }
        let range = NSRange(
            location: utf16Length(oldScalars[..<prefix]),
            length: utf16Length(oldScalars[prefix..<(oldScalars.count - suffix)])
        )
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: newScalars[prefix..<(newScalars.count - suffix)])
        let replacement = String(scalars)
        guard range.length > 0 || !replacement.isEmpty else {
            lastSyncedText = text
            return true
        }

        textView.breakUndoCoalescing()
        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }
        guard textView.shouldChangeText(in: range, replacementString: replacement) else { return false }
        // Synced before the edit lands, so textDidChange does not write the
        // embedder's own text back through the binding.
        lastSyncedText = text
        // Typing attributes, so text landing in an empty document is not left
        // in the system font where nothing restyles it (raw source mode).
        textView.textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: replacement, attributes: textView.typingAttributes))
        textView.didChangeText()
        textView.undoManager?.setActionName(undoName)
        textView.breakUndoCoalescing()
        return true
    }
}
