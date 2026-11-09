import Foundation
import Observation
import AndesiteCore

/// What the inspector shows for the active document. Two sources, kept
/// apart on purpose:
///
/// - the editor's text, unsaved edits included, for the outline, the
///   properties and the tags (`analysis`), re-parsed once typing pauses;
/// - the index, for backlinks and outgoing links, refreshed when the
///   document or the index changes (`VaultModel.indexGeneration`), so they
///   catch up once a save, an outside edit or a sync has been indexed.
///
/// Results are applied only if they still belong to the document shown.
@MainActor @Observable
final class InspectorModel {
    private(set) var documentID: Data?
    private(set) var analysis = NoteAnalysis.empty
    private(set) var backlinks: [BacklinkGroup] = []
    private(set) var outgoing: [OutgoingLink] = []
    /// False until the links of the current document have loaded once.
    private(set) var linksLoaded = false
    /// The first line visible in the editor, to mark the current heading.
    var visibleLine = 1

    @ObservationIgnored private var analyzedText: String?
    @ObservationIgnored private var linksKey: LinksKey?
    @ObservationIgnored private var pending: Task<Void, Never>?
    /// How long typing must pause before the text is parsed again.
    @ObservationIgnored private let debounce: Duration

    private struct LinksKey: Equatable {
        let id: Data
        let path: String
        let generation: Int
    }

    init(debounce: Duration = .milliseconds(200)) {
        self.debounce = debounce
    }

    /// The heading whose section is at the top of the editor.
    var currentHeading: NoteAnalysis.Heading? { analysis.heading(containing: visibleLine) }

    /// Follows `model`: called whenever its active document, that
    /// document's text or the index changes. A new document is shown at
    /// once; edits to the same one are parsed after a pause.
    func follow(_ model: VaultModel) {
        let id = model.openDocument?.id
        let switched = id != documentID
        if switched { show(id) }
        pending?.cancel()
        pending = Task { [debounce] in
            if !switched, model.openDocument?.text != analyzedText {
                try? await Task.sleep(for: debounce)
                guard !Task.isCancelled else { return }
            }
            await refresh(from: model)
        }
    }

    /// Brings everything up to date with `model` now: parses the text if it
    /// changed and reloads the links if the document or the index changed.
    func refresh(from model: VaultModel) async {
        guard let document = model.openDocument else {
            show(nil)
            return
        }
        if document.id != documentID { show(document.id) }
        let id = document.id
        if document.text != analyzedText {
            let text = document.text
            let result = await Task.detached(priority: .userInitiated) { NoteAnalysis(text) }.value
            guard !Task.isCancelled, documentID == id else { return }
            analysis = result
            analyzedText = text
        }
        let key = LinksKey(id: id, path: document.path, generation: model.indexGeneration)
        guard key != linksKey else { return }
        do {
            let incoming = try await model.links(of: document.path, direction: .incoming)
            let outgoing = try await model.links(of: document.path, direction: .outgoing)
            guard !Task.isCancelled, documentID == id else { return }
            backlinks = BacklinkGroup.grouped(incoming.filter { $0.sourceID != id })
            self.outgoing = OutgoingLink.items(outgoing, from: id)
            linksKey = key
            linksLoaded = true
        } catch {
            // Not indexed yet (a new note, or the first scan): the next
            // index change tries again.
            guard documentID == id else { return }
            linksLoaded = true
        }
    }

    private func show(_ id: Data?) {
        documentID = id
        analysis = .empty
        analyzedText = nil
        backlinks = []
        outgoing = []
        linksKey = nil
        linksLoaded = false
        visibleLine = 1
    }
}
