#if os(macOS)
import AppKit
import MarkdownEngine

/// Resolves Andesite ![[attachment|width]] references without prescribing
/// any filesystem layout. Callers supply accessible URLs from their vault.
struct AndesiteEmbeddedImageProvider: EmbeddedImageProvider {
    let resolveURL: @Sendable (String) -> URL?

    func image(for reference: EmbeddedImageRequest) -> NSImage? {
        guard let url = resolveURL(reference.name), url.isFileURL else {
            return nil
        }
        return NSImage(contentsOf: url)
    }

    func fingerprint() -> AnyHashable { 0 }
}
#endif
