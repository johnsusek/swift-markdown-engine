//
//  MarkdownStyler+Alerts.swift
//  MarkdownEngine
//
//  An alert colors its blockquote bar, and shows its symbol and title over
//  the `[!KIND]` marker until the caret enters it.
//

import AppKit

extension AlertScan: DocumentScanStyling {
    func style(selection: NSRange?, ctx: MarkdownStyler.StylingContext, styled: inout [StyledRange]) {
        guard !alerts.isEmpty else { return }
        let alertExtension = ctx.configuration.extensions.lazy.compactMap { $0 as? AlertExtension }.first ?? AlertExtension()
        let active = activeRanges(for: selection)

        for alert in alerts where !ctx.outsideScope(alert.range) {
            let color = alertExtension.color(of: alert.kind)
            styled.append((alert.range, [.blockquoteAccent: color]))
            guard !active.contains(alert.marker) else { continue }

            var titleRange = alert.marker
            if let symbol = NSImage(systemSymbolName: Self.symbol(of: alert.kind), accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [color])) {
                let anchor = NSRange(location: alert.marker.location, length: 1)
                let size = ctx.baseFont.pointSize * 0.85
                styled.append((anchor, [.spellingState: 0]))
                styled.append(MarkdownStyler.imageGlyph(symbol, anchor: anchor, size: NSSize(width: size, height: size), ctx: ctx))
                titleRange = NSRange(location: titleRange.location + 1, length: titleRange.length - 1)
            }
            guard let title = MarkdownStyler.projectedText(alert.kind.rawValue.capitalized, in: titleRange) else { continue }
            styled.append((titleRange, [
                .displayReplacement: title, .spellingState: 0, .kern: 0, .foregroundColor: color,
                .font: NSFontManager.shared.convert(ctx.baseFont, toHaveTrait: .boldFontMask),
            ]))
        }
    }

    private static func symbol(of kind: AlertExtension.Kind) -> String {
        switch kind {
        case .note: return "info.circle"
        case .tip: return "lightbulb"
        case .important: return "exclamationmark.circle"
        case .warning: return "exclamationmark.triangle"
        case .caution: return "exclamationmark.octagon"
        }
    }
}
