# MarkdownEngine (vendored)

A copy of [nodes-app/swift-markdown-engine](https://github.com/nodes-app/swift-markdown-engine)
0.12.0 (Apache-2.0, see LICENSE), the editor Andesite uses on the Mac.
It is vendored so that the same engine can run on iOS and iPadOS: the upstream
package is macOS-only. Changes from upstream:

- iOS as a platform; `PlatformTypes.swift` maps the AppKit types the shared
  code uses onto UIKit.
- The parser, styling, rendering and editing logic build on both platforms;
  AppKit-only pieces (NSTextView host, menus, cursors, pasteboard) are under
  `#if os(macOS)`, with a UIKit host (`TextView/iOS`) beside them.
