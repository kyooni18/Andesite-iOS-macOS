import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The few things shared views do differently on the Mac and on iOS.
@MainActor
enum PlatformSupport {
    /// Whether ⌘ is held during a click (open in a new tab). Taps never are.
    static var commandHeld: Bool {
        #if os(macOS)
        NSEvent.modifierFlags.contains(.command)
        #else
        false
        #endif
    }

    /// Opens a web (or other) link in its app.
    static func open(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }
}

import SwiftUI

extension View {
    /// Escape on the Mac; iOS has no exit command (hardware Escape on iPad
    /// already ends editing).
    func onEscape(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onExitCommand(perform: action)
        #else
        self
        #endif
    }

    /// A checkbox on the Mac, a switch on iOS.
    func checkboxStyle() -> some View {
        #if os(macOS)
        toggleStyle(.checkbox)
        #else
        toggleStyle(.switch)
        #endif
    }

    /// A text field date picker on the Mac, the compact button on iOS.
    func fieldDatePickerStyle() -> some View {
        #if os(macOS)
        datePickerStyle(.field)
        #else
        datePickerStyle(.compact)
        #endif
    }
}

/// The path AndesiteCore wants for a vault folder: absolute, without
/// symlinks or a trailing slash. Also the key its sync settings and token
/// are stored under.
enum VaultPath {
    nonisolated static func canonical(_ url: URL) -> String {
        #if os(macOS)
        var path = url.resolvingSymlinksInPath().path(percentEncoded: false)
        #else
        // On a device the app's container is under /var, a symlink to
        // /private/var. `resolvingSymlinksInPath` strips "/private" again
        // (by design), leaving a path through the symlink, which the backend
        // rightly refuses; realpath gives the real one.
        var path = realPath(url.standardizedFileURL.path(percentEncoded: false))
        #endif
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    /// `path` with every symlink resolved, for a path that may not exist
    /// yet (its deepest existing folder is resolved, the rest appended).
    nonisolated static func realPath(_ path: String) -> String {
        var existing = path
        var rest: [String] = []
        while !existing.isEmpty, existing != "/" {
            if let resolved = realpath(existing, nil) {
                defer { free(resolved) }
                let base = String(cString: resolved)
                return ([base] + rest.reversed()).joined(separator: "/")
            }
            rest.append((existing as NSString).lastPathComponent)
            existing = (existing as NSString).deletingLastPathComponent
        }
        return path
    }
}
