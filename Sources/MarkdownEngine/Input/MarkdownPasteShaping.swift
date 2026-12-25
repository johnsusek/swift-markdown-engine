//
//  MarkdownPasteShaping.swift
//  MarkdownEngine
//
//  Fits pasted text to the list item, quote or code block the caret is on, so
//  a paste doesn't double the structure that's already there (`- - item`,
//  `> > quote`, nested fences) or fall out of the list it lands in.
//

import Foundation

extension MarkdownLists {
    /// One quote level at line start: `>` plus the single space after it.
    private static let quoteLevelRegex = try! NSRegularExpression(pattern: #"^ {0,3}> ?"#)
    private static let unorderedMarkerRegex = try! NSRegularExpression(pattern: #"^(\s*)[-*+](?=[ \t])"#)
    private static let thematicBreakRegex = try! NSRegularExpression(pattern: #"^\s*([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)

    /// Shapes text pasted at `location`:
    /// - On a quote line, pasted lines lose one `>` level before the quote's own
    ///   prefix is added back to every line after the first; the first line loses
    ///   its `>` too when the quote line is empty.
    /// - On an empty list item with the caret at its end, a pasted first line that
    ///   is itself a list item drops its marker (`- `, `1. `, `- [ ] `).
    /// - On a list item, when the paste is a list, lines after the first take the
    ///   item's indentation and, for an unordered item, its bullet character.
    static func shapedPaste(_ pasted: String, at location: Int, in document: String) -> String {
        let ns = document as NSString
        guard location >= 0, location <= ns.length else { return pasted }
        let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
        let line = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)
        let lineLength = (line as NSString).length
        let atLineEnd = location == lineRange.location + lineLength
        var lines = pasted.components(separatedBy: "\n")

        if let quote = firstMatch(blockquoteRegex, in: line) {
            let isEmpty = atLineEnd && quote.range.length == lineLength
            for index in lines.indices where index > 0 || isEmpty {
                lines[index] = quoteLevelRegex.stringByReplacingMatches(
                    in: lines[index], range: NSRange(location: 0, length: (lines[index] as NSString).length), withTemplate: "")
            }
            return blockquoteContinuedPaste(lines.joined(separator: "\n"), at: location, in: document)
        }

        guard let item = firstMatch(listRegex, in: line),
              let pastedItem = firstMatch(listRegex, in: lines[0])
        else { return pasted }

        if atLineEnd, item.range.length == lineLength {
            lines[0] = (lines[0] as NSString).substring(from: pastedItem.range.length)
        }

        let nsLine = line as NSString
        let indent = nsLine.substring(to: firstMatch(leadingWhitespaceRegex, in: line)?.range.length ?? 0)
        let marker = nsLine.substring(with: NSRange(location: (indent as NSString).length, length: 1))
        let unordered = ["-", "*", "+"].contains(marker)
        var inFence = false

        for index in lines.indices.dropFirst() {
            var text = lines[index]
            let trimmed = text.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
            } else if unordered, !inFence, firstMatch(thematicBreakRegex, in: text) == nil {
                text = unorderedMarkerRegex.stringByReplacingMatches(
                    in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "$1" + marker)
            }

            lines[index] = text.isEmpty ? text : indent + text
        }

        return lines.joined(separator: "\n")
    }

    /// Text pasted inside a code block, minus its own outer fences when it is one
    /// whole fenced block, so the fences don't close the block it lands in. A
    /// paste with fences inside (several blocks) goes in as copied.
    static func codePaste(_ pasted: String) -> String {
        let lines = pasted.trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        let trimmed = lines.map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count >= 2,
              let fence = ["`", "~"].first(where: { trimmed[0].hasPrefix(String(repeating: $0, count: 3)) })
        else { return pasted }
        let isFence: (String) -> Bool = { $0.hasPrefix(String(repeating: fence, count: 3)) }
        guard isFence(trimmed[trimmed.count - 1]),
              trimmed[trimmed.count - 1].allSatisfy({ String($0) == fence }),
              !trimmed.dropFirst().dropLast().contains(where: isFence)
        else { return pasted }
        return lines.dropFirst().dropLast().joined(separator: "\n")
    }

    private static func firstMatch(_ regex: NSRegularExpression, in text: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
}
