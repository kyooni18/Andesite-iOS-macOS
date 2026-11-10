#if os(macOS)
import AppKit
#else
import UIKit
#endif
import MarkdownEngine

/// Resolves Andesite ![[attachment|width]] references without prescribing
/// any filesystem layout. Callers supply accessible URLs from their vault.
struct AndesiteEmbeddedImageProvider: EmbeddedImageProvider {
    let resolveURL: @Sendable (String) -> URL?

    func image(for reference: EmbeddedImageRequest) -> NSImage? {
        guard let url = resolveURL(reference.name), url.isFileURL else {
            return nil
        }
        #if os(macOS)
        return NSImage(contentsOf: url)
        #else
        return UIImage(contentsOfFile: url.path(percentEncoded: false))
        #endif
    }

    func fingerprint() -> AnyHashable { 0 }
}
