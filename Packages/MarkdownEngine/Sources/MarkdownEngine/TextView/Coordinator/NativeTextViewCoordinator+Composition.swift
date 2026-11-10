//
//  NativeTextViewCoordinator+Composition.swift
//  MarkdownEngine
//
//  Text being composed by an input method (a Hangul syllable, kana before
//  conversion) is "marked text". `textDidChange` leaves the binding alone
//  while there is any, so a syllable still being composed never reached the
//  embedder: pausing after typing Korean left the last syllable unsaved,
//  and it only arrived when Return or Space committed it. Leaving the note
//  then lost it.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension NativeTextViewCoordinator {
    /// Hands the binding the text as shown, including the part still being
    /// composed. The composition itself is left alone: the binding and
    /// `lastSyncedText` move together, so the update pass this causes sees
    /// nothing new and doesn't touch the text view. Only the binding is
    /// written; the incremental wiki-link state stays with `textDidChange`,
    /// which runs once the composition is committed.
    func syncComposingText(_ textView: NSTextView) {
        guard !composingSyncScheduled else { return }
        composingSyncScheduled = true
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self else { return }
            self.composingSyncScheduled = false
            // Also when the composition has ended: one emptied by deleting
            // never reaches textDidChange, and after a commit this matches
            // what textDidChange synced.
            guard let textView, !self.isRebuildingDocument else { return }
            let display = textView.string
            let storage = self.configuration.rawSourceMode
                ? display
                : WikiLinkService.makeStorageState(
                    from: display,
                    existingMetadata: self.wikiLinkMetadata,
                    textStorage: textView.textStorage
                ).storage
            guard storage != self.lastSyncedText else { return }
            self.lastSyncedText = storage
            self.text = storage
        }
    }
}
