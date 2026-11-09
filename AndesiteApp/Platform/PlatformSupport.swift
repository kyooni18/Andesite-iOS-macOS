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
