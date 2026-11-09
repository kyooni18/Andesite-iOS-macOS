#if os(macOS)
import Foundation
import MarkdownEngine

/// Treats every `[[wiki link]]` as a link the user can click. The app works
/// out what it points to when it is clicked, and creates the note if it does
/// not exist yet, as Obsidian does; the engine's default resolver knows no
/// targets, so it would leave every link greyed out and unclickable.
struct AndesiteWikiLinks: WikiLinkResolver {
    func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? {
        WikiLinkResolution(id: displayName, exists: true)
    }
}
#endif
