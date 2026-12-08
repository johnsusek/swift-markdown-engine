//
//  AlertExtension.swift
//  MarkdownEngine
//
//  GitHub alerts: a blockquote that opens with `[!NOTE]`, `[!TIP]`,
//  `[!IMPORTANT]`, `[!WARNING]` or `[!CAUTION]` on a line of its own shows a
//  symbol and a title in place of the marker, and draws its bar in the
//  alert's color. Not registered by default; embedders opt in via:
//
//      configuration.extensions = [AlertExtension()]
//

import AppKit

public struct AlertExtension: MarkdownExtension, DocumentExtension {

    public static let identifier = "alert"

    /// The five alert types GitHub renders.
    public enum Kind: String, CaseIterable, Sendable {
        case note, tip, important, warning, caution
    }

    /// GitHub's colors, as system colors so they follow the appearance.
    public static let defaultColors: [Kind: NSColor] = [
        .note: .systemBlue, .tip: .systemGreen, .important: .systemPurple, .warning: .systemOrange, .caution: .systemRed,
    ]

    /// The bar, symbol and title color of each kind. A kind missing here
    /// takes its default color.
    public let colors: [Kind: NSColor]
    let settingsFingerprint: String

    public init(colors: [Kind: NSColor] = AlertExtension.defaultColors) {
        self.colors = colors
        settingsFingerprint = String(colors.hashValue)
    }

    public var id: String { Self.identifier }

    public func contentAttributes(theme: MarkdownEditorTheme) -> [NSAttributedString.Key: Any] { [:] }

    public func html(childrenHTML: String) -> String { childrenHTML }

    func scan(_ text: NSString, tokens: [MarkdownToken], claimed: [NSRange]) -> any DocumentScan {
        AlertScan(text, tokens: tokens, claimed: claimed)
    }

    func color(of kind: Kind) -> NSColor {
        colors[kind] ?? Self.defaultColors[kind] ?? .controlAccentColor
    }
}

/// The alerts in one text.
struct AlertScan: DocumentScan {
    struct Alert {
        let kind: AlertExtension.Kind
        /// `[!NOTE]`.
        let marker: NSRange
        /// The `>` that opens the blockquote's last line. It moves when the
        /// quote gains or loses a line, which `marker` alone would not show.
        let lastQuoteMark: NSRange
        /// Every line of the blockquote.
        let range: NSRange
    }

    private static let quote = try! NSRegularExpression(pattern: #"^[ \t]{0,3}>"#)
    private static let alert = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}>[ \t]*(\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\])[ \t]*(?=\r?$)"#,
        options: [.anchorsMatchLines, .caseInsensitive]
    )

    let alerts: [Alert]

    init(_ text: NSString, tokens: [MarkdownToken], claimed: [NSRange]) {
        guard text.range(of: "[!").location != NSNotFound else {
            alerts = []
            return
        }
        let protected = ProtectedSource(tokens: tokens, claimed: claimed)
        let source = text as String
        func quoteMark(_ line: NSRange) -> NSRange? { Self.quote.firstMatch(in: source, options: [.anchored], range: line)?.range }

        var alerts: [Alert] = []
        for match in Self.alert.matches(in: source, range: NSRange(location: 0, length: text.length))
        where !protected.intersects(match.range) {
            let line = text.lineRange(for: match.range)
            // Only the blockquote's first line can make it an alert.
            if line.location > 0, quoteMark(text.lineRange(for: NSRange(location: line.location - 1, length: 0))) != nil { continue }
            guard let kind = AlertExtension.Kind(rawValue: text.substring(with: match.range(at: 2)).lowercased()),
                  var lastQuoteMark = quoteMark(line) else { continue }
            var end = NSMaxRange(line)
            while end < text.length {
                let next = text.lineRange(for: NSRange(location: end, length: 0))
                guard let mark = quoteMark(next) else { break }
                lastQuoteMark = mark
                end = NSMaxRange(next)
            }
            alerts.append(Alert(
                kind: kind, marker: match.range(at: 1), lastQuoteMark: lastQuoteMark,
                range: NSRange(location: line.location, length: end - line.location)
            ))
        }
        self.alerts = alerts
    }

    var markers: [NSRange] { alerts.flatMap { [$0.marker, $0.lastQuoteMark] } }

    func activeRanges(for selection: NSRange?) -> Set<NSRange> {
        DocumentScans.ranges(alerts.map(\.marker), touchedBy: selection)
    }
}
