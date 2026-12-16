//
//  NativeTextView+FindTarget.swift
//  MarkdownEngine
//
//  Find commands handed to another responder (`NativeTextViewWrapper.findTarget`),
//  for an editor that is one part of a larger view: a composer under a transcript
//  searches the transcript.
//

import AppKit

extension NativeTextView {
    override func performTextFinderAction(_ sender: Any?) {
        guard let findTarget else {
            super.performTextFinderAction(sender)
            return
        }
        findTarget.performTextFinderAction(sender)
    }
}
