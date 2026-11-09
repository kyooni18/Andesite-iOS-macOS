# AndesiteMarkdownUI

A SwiftUI text field for Andesite Markdown, using Segno's native Markdown
engine and its own code-block presentation on macOS.

```swift
import AndesiteMarkdownUI

@State private var markdown = ""

var body: some View {
    SegnoMarkdownEditor(
        "Write Markdown…",
        text: $markdown,
        fontName: "AvenirNext-Regular",
        fontSize: 17,
        codeFontName: "Menlo"
    )
}
```

On macOS, an NSFont can also be supplied directly as font:.
The value is always a regular Binding<String> containing the original Markdown,
never the rendered display representation. A read-only field uses
isEditable: false; .disabled(true) also works.

## Andesite syntax

The editor preserves AndesiteCore's documented Obsidian-compatible forms:

- [[Note]], [[Note#Heading|Display name]], [[#^block-id]]
- ![[attachment.png|300]], ![[Note]]
- YAML frontmatter properties and tags, nested inline #project/subtag
- Markdown links, code, headings, task lists, and block IDs (^block-id)

Segno's engine stores links as [[display|opaque-id]]. This package reversibly
adapts aliased links so Andesite's [[target|alias]] stays the bound source,
including while typing elsewhere in a note. It never swaps references inside
code fences, inline code, indented code, escaped brackets, or embeds. The
editor does not rewrite YAML, tags, block IDs, or attachments.

Pass onOpenWikiLink: { target in ... } to handle navigation through your vault.
Pass imageURLForEmbed: { name in ... } for file-backed image previews. The
URL must be a readable local file URL; without a resolver, missing images do
not render. Actual backlinks, ambiguous link resolution, document lookup,
attachment access permissions, and YAML schema validation remain the
responsibility of AndesiteCore/the host app.

For unsupported presentation syntax, set rawSourceMode: true to display
and edit literal source (it disables Segno's rich-text presentation).

On iOS and visionOS the field falls back to a plain TextEditor, because
the Segno engine is AppKit-only.

## Maintenance

SegnoCodeBlockViews.swift is adapted from
~/Code/Segno/Marks/CodeBlockViews.swift. Review if Segno's original changes.
MarkdownEngine is pinned to 0.12.0, matching Segno's version.

Round-trip tests: swift test --package-path Packages/AndesiteMarkdownUI
