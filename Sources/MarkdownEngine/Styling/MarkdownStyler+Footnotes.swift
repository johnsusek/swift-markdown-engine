//
//  MarkdownStyler+Footnotes.swift
//  MarkdownEngine
//
//  A footnote reference shows its number raised and small, a definition its
//  number and a period, both in the link color and both links to the other.
//

import AppKit

extension FootnoteScan: DocumentScanStyling {
    func style(selection: NSRange?, ctx: MarkdownStyler.StylingContext, styled: inout [StyledRange]) {
        let active = activeRanges(for: selection)
        for note in footnotes where !active.contains(note.marker) && !ctx.outsideScope(note.marker) {
            let label = note.isDefinition ? "\(note.number)." : "\(note.number)"
            guard let display = MarkdownStyler.projectedText(label, in: note.marker),
                  let url = URL(string: note.destination) else { continue }
            let size = ctx.baseFont.pointSize * (note.isDefinition ? 1 : 0.75)
            styled.append((note.marker, [
                .displayReplacement: display, .kern: 0, .spellingState: 0,
                .font: NSFontManager.shared.convert(ctx.baseFont, toSize: size),
                .baselineOffset: note.isDefinition ? 0 : ctx.baseFont.pointSize * 0.33,
                .foregroundColor: ctx.configuration.theme.link,
                .link: url, .linkDestination: note.destination,
            ]))
        }
    }
}
