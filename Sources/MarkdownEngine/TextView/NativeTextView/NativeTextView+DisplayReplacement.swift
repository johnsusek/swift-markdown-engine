//
//  NativeTextView+DisplayReplacement.swift
//  MarkdownEngine
//
//  Lays out `.displayReplacement` text in place of the source under it. The
//  content storage asks its delegate for each paragraph; a paragraph with no
//  replacement keeps the default. Selection, editing, undo and copy all see
//  the source, because the replacement has the same UTF-16 length and lives
//  only in the paragraph handed to layout.
//

import AppKit

extension NativeTextView: NSTextContentStorageDelegate {
    /// Takes the content storage's paragraphs while a document extension is
    /// registered, and gives them back when none is.
    func updateDisplayReplacementDelegate() {
        guard let storage = textLayoutManager?.textContentManager as? NSTextContentStorage else { return }
        if !configuration.documentExtensions.isEmpty {
            storage.delegate = self
        } else if storage.delegate === self {
            storage.delegate = nil
        }
    }

    func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        guard let original = textContentStorage.attributedString, NSMaxRange(range) <= original.length else { return nil }

        var replacements: [(range: NSRange, text: String)] = []
        original.enumerateAttribute(.displayReplacement, in: range) { value, replacementRange, _ in
            guard let text = value as? String, !text.isEmpty else { return }
            let length = text.utf16.count
            guard replacementRange.length.isMultiple(of: length) else { return }
            for offset in stride(from: replacementRange.location, to: NSMaxRange(replacementRange), by: length) {
                replacements.append((NSRange(location: offset - range.location, length: length), text))
            }
        }
        guard !replacements.isEmpty else { return nil }

        let rendered = NSMutableAttributedString(attributedString: original.attributedSubstring(from: range))
        for replacement in replacements {
            rendered.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        return NSTextParagraph(attributedString: rendered)
    }
}
