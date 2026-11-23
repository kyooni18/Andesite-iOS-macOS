import Foundation

// The iOS keyboard toolbar's contents: a main row of entries (popup groups
// and individual buttons) and, for each group, a secondary row of actions.
// Everything here is plain data so it can be tested and edited in Settings;
// the UIKit bar is in iOS/MarkdownKeyboardBar.swift.

/// One thing the toolbar can do.
public enum ToolbarAction: String, CaseIterable, Sendable {
    // Text styles
    case bold, italic, strikethrough, highlight, code
    // Headings
    case heading1, heading2, heading3, heading4, heading5, heading6
    // Links, embeds and other insertions
    case wikiLink, embed, image, link, tag, codeBlock
    // Table presets (columns × body rows)
    case table2x2, table3x3, table4x4, table5x3
    // Individual buttons
    case bulletList, numberedList, checklist, quote, outdent, indent

    /// The popup this action lives in; nil for an individual button.
    public var group: ToolbarGroup? {
        switch self {
        case .bold, .italic, .strikethrough, .highlight, .code: .format
        case .heading1, .heading2, .heading3, .heading4, .heading5, .heading6: .heading
        case .wikiLink, .embed, .image, .link, .tag, .codeBlock: .insert
        case .table2x2, .table3x3, .table4x4, .table5x3: .table
        case .bulletList, .numberedList, .checklist, .quote, .outdent, .indent: nil
        }
    }

    /// The existing formatting command, for actions that have one.
    public var markdownFormat: MarkdownFormat? {
        switch self {
        case .bold: .bold
        case .italic: .italic
        case .strikethrough: .strikethrough
        case .highlight: .highlight
        case .code: .code
        case .wikiLink: .wikiLink
        case .link: .link
        case .tag: .tag
        case .bulletList: .bulletList
        case .numberedList: .numberedList
        case .checklist: .checklist
        case .quote: .quote
        case .outdent: .outdent
        case .indent: .indent
        default: nil
        }
    }

    /// The edit for actions without a `MarkdownFormat` (headings, embeds,
    /// code blocks, table presets); nil for the others.
    public func edit(in text: String, selection: NSRange) -> MarkdownEdit? {
        switch self {
        case .heading1: MarkdownFormatting.heading(level: 1, in: text, selection: selection)
        case .heading2: MarkdownFormatting.heading(level: 2, in: text, selection: selection)
        case .heading3: MarkdownFormatting.heading(level: 3, in: text, selection: selection)
        case .heading4: MarkdownFormatting.heading(level: 4, in: text, selection: selection)
        case .heading5: MarkdownFormatting.heading(level: 5, in: text, selection: selection)
        case .heading6: MarkdownFormatting.heading(level: 6, in: text, selection: selection)
        case .embed: MarkdownFormatting.embed(in: text, selection: selection)
        case .image: MarkdownFormatting.image(in: text, selection: selection)
        case .codeBlock: MarkdownFormatting.codeBlock(in: text, selection: selection)
        case .table2x2: MarkdownFormatting.table(columns: 2, rows: 2, in: text, selection: selection)
        case .table3x3: MarkdownFormatting.table(columns: 3, rows: 3, in: text, selection: selection)
        case .table4x4: MarkdownFormatting.table(columns: 4, rows: 4, in: text, selection: selection)
        case .table5x3: MarkdownFormatting.table(columns: 5, rows: 3, in: text, selection: selection)
        default: nil
        }
    }

    public var title: String {
        if let format = markdownFormat { return format.title }
        switch self {
        case .heading1: return String(localized: "Heading 1", bundle: .module)
        case .heading2: return String(localized: "Heading 2", bundle: .module)
        case .heading3: return String(localized: "Heading 3", bundle: .module)
        case .heading4: return String(localized: "Heading 4", bundle: .module)
        case .heading5: return String(localized: "Heading 5", bundle: .module)
        case .heading6: return String(localized: "Heading 6", bundle: .module)
        case .embed: return String(localized: "Embed", bundle: .module)
        case .image: return String(localized: "Image", bundle: .module)
        case .codeBlock: return String(localized: "Code Block", bundle: .module)
        case .table2x2: return String(localized: "Table 2 × 2", bundle: .module)
        case .table3x3: return String(localized: "Table 3 × 3", bundle: .module)
        case .table4x4: return String(localized: "Table 4 × 4", bundle: .module)
        case .table5x3: return String(localized: "Table 5 × 3", bundle: .module)
        default: return rawValue
        }
    }

    /// An SF Symbol, or nil when the button shows `label` instead.
    public var symbol: String? {
        if let format = markdownFormat {
            return format == .wikiLink || format == .tag ? nil : format.systemImage
        }
        switch self {
        case .image: return "photo"
        case .codeBlock: return "curlybraces"
        default: return nil
        }
    }

    /// A short text for buttons without a symbol.
    public var label: String {
        switch self {
        case .wikiLink: "[[ ]]"
        case .embed: "![[ ]]"
        case .tag: "#"
        case .heading1: "H1"
        case .heading2: "H2"
        case .heading3: "H3"
        case .heading4: "H4"
        case .heading5: "H5"
        case .heading6: "H6"
        case .table2x2: "2×2"
        case .table3x3: "3×3"
        case .table4x4: "4×4"
        case .table5x3: "5×3"
        default: ""
        }
    }
}

/// A popup: one button on the main row that opens a secondary row.
public enum ToolbarGroup: String, CaseIterable, Sendable {
    case format, heading, insert, table

    public var title: String {
        switch self {
        case .format: String(localized: "Text Style", bundle: .module)
        case .heading: String(localized: "Headings", bundle: .module)
        case .insert: String(localized: "Insert", bundle: .module)
        case .table: String(localized: "Table", bundle: .module)
        }
    }

    public var symbol: String {
        switch self {
        case .format: "textformat"
        case .heading: "textformat.size"
        case .insert: "plus.square.on.square"
        case .table: "tablecells"
        }
    }

    /// Every action in the popup, in its default order.
    public var actions: [ToolbarAction] { ToolbarAction.allCases.filter { $0.group == self } }
}

/// A slot on the main row: a popup group or an individual button.
public enum ToolbarEntry: Hashable, Sendable {
    case group(ToolbarGroup)
    case action(ToolbarAction)

    public var id: String {
        switch self {
        case .group(let group): "group." + group.rawValue
        case .action(let action): "action." + action.rawValue
        }
    }

    public init?(id: String) {
        if id.hasPrefix("group."), let group = ToolbarGroup(rawValue: String(id.dropFirst(6))) {
            self = .group(group)
        } else if id.hasPrefix("action."), let action = ToolbarAction(rawValue: String(id.dropFirst(7))),
                  action.group == nil {
            self = .action(action)
        } else {
            return nil
        }
    }

    public var title: String {
        switch self {
        case .group(let group): group.title
        case .action(let action): action.title
        }
    }

    public var symbol: String? {
        switch self {
        case .group(let group): group.symbol
        case .action(let action): action.symbol
        }
    }

    /// Every entry the main row can hold.
    public static var all: [ToolbarEntry] {
        ToolbarGroup.allCases.map(ToolbarEntry.group)
            + ToolbarAction.allCases.filter { $0.group == nil }.map(ToolbarEntry.action)
    }
}

/// What the toolbar shows and how it behaves; saved in UserDefaults.
public struct KeyboardToolbarLayout: Equatable, Sendable {
    /// The main row, left to right. Entries not listed are hidden.
    public var entries: [ToolbarEntry]
    /// The actions shown in each popup, left to right. Missing means all.
    public var groupActions: [ToolbarGroup: [ToolbarAction]]
    /// Recently used popup actions, newest first.
    public var recents: [ToolbarAction]
    /// How many recent actions are pinned at the left of the main row (0...3).
    public var shortcutCount: Int
    /// Whether a popup stays open after choosing in it (otherwise it closes).
    public var popupStaysOpen: Bool

    public static let maxShortcuts = 3
    static let recentsLimit = 12

    public init(entries: [ToolbarEntry], groupActions: [ToolbarGroup: [ToolbarAction]] = [:],
                recents: [ToolbarAction] = [], shortcutCount: Int = 1, popupStaysOpen: Bool = true) {
        self.entries = entries
        self.groupActions = groupActions
        self.recents = recents
        self.shortcutCount = shortcutCount
        self.popupStaysOpen = popupStaysOpen
    }

    public static let standard = KeyboardToolbarLayout(
        entries: [.group(.format), .group(.heading), .group(.insert), .group(.table),
                  .action(.bulletList), .action(.checklist), .action(.numberedList), .action(.quote),
                  .action(.outdent), .action(.indent)],
        recents: [.bold])

    // MARK: Reading

    /// The actions in `group`'s popup.
    public func actions(in group: ToolbarGroup) -> [ToolbarAction] {
        groupActions[group] ?? group.actions
    }

    /// Entries that aren't on the main row.
    public var hiddenEntries: [ToolbarEntry] { ToolbarEntry.all.filter { !entries.contains($0) } }

    /// Actions of `group` that aren't in its popup.
    public func hiddenActions(in group: ToolbarGroup) -> [ToolbarAction] {
        let shown = actions(in: group)
        return group.actions.filter { !shown.contains($0) }
    }

    /// The recent actions pinned at the left of the main row: the newest
    /// ones whose popup is on the bar and still holds them.
    public var shortcuts: [ToolbarAction] {
        let count = min(max(shortcutCount, 0), Self.maxShortcuts)
        let usable = recents.filter { action in
            guard let group = action.group, entries.contains(.group(group)) else { return false }
            return actions(in: group).contains(action)
        }
        return Array(usable.prefix(count))
    }

    // MARK: Changing

    /// Remembers that `action` was used: popup actions move to the front of
    /// the recents (individual buttons are already on the bar).
    public mutating func recordUse(_ action: ToolbarAction) {
        guard action.group != nil else { return }
        recents.removeAll { $0 == action }
        recents.insert(action, at: 0)
        if recents.count > Self.recentsLimit { recents.removeLast(recents.count - Self.recentsLimit) }
    }

    /// Shows `entry` at the end of the main row.
    public mutating func show(_ entry: ToolbarEntry) {
        if !entries.contains(entry) { entries.append(entry) }
    }

    public mutating func hide(_ entry: ToolbarEntry) { entries.removeAll { $0 == entry } }

    public mutating func show(_ action: ToolbarAction) {
        guard let group = action.group else { return }
        var shown = actions(in: group)
        if !shown.contains(action) { shown.append(action) }
        groupActions[group] = shown
    }

    public mutating func hide(_ action: ToolbarAction) {
        guard let group = action.group else { return }
        groupActions[group] = actions(in: group).filter { $0 != action }
    }

    public mutating func setActions(_ actions: [ToolbarAction], in group: ToolbarGroup) {
        groupActions[group] = actions.filter { $0.group == group }
    }

    /// Restores the layout, keeping nothing (recents included).
    public mutating func reset() { self = .standard }
}

// MARK: Saving

extension KeyboardToolbarLayout: Codable {
    private enum Key: String, CodingKey {
        case entries, groupActions, recents, shortcutCount, popupStaysOpen
    }

    /// Unknown or duplicate ids (from a newer version, say) are dropped.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        var seen = Set<ToolbarEntry>()
        entries = try c.decode([String].self, forKey: .entries).compactMap(ToolbarEntry.init(id:)).filter { seen.insert($0).inserted }
        var groups: [ToolbarGroup: [ToolbarAction]] = [:]
        for (name, ids) in try c.decodeIfPresent([String: [String]].self, forKey: .groupActions) ?? [:] {
            guard let group = ToolbarGroup(rawValue: name) else { continue }
            var shown = Set<ToolbarAction>()
            groups[group] = ids.compactMap(ToolbarAction.init(rawValue:)).filter { $0.group == group && shown.insert($0).inserted }
        }
        groupActions = groups
        recents = (try c.decodeIfPresent([String].self, forKey: .recents) ?? []).compactMap(ToolbarAction.init(rawValue:))
        shortcutCount = min(max(try c.decodeIfPresent(Int.self, forKey: .shortcutCount) ?? 1, 0), Self.maxShortcuts)
        popupStaysOpen = try c.decodeIfPresent(Bool.self, forKey: .popupStaysOpen) ?? true
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(entries.map(\.id), forKey: .entries)
        try c.encode(Dictionary(uniqueKeysWithValues: groupActions.map { ($0.key.rawValue, $0.value.map(\.rawValue)) }), forKey: .groupActions)
        try c.encode(recents.map(\.rawValue), forKey: .recents)
        try c.encode(shortcutCount, forKey: .shortcutCount)
        try c.encode(popupStaysOpen, forKey: .popupStaysOpen)
    }
}

public enum KeyboardToolbarStore {
    public static let key = "editorKeyboardToolbarLayout"
    /// Posted after Settings saves, so an open keyboard bar rebuilds.
    public static let didChange = Notification.Name("AndesiteKeyboardToolbarLayoutDidChange")

    public static func load(from defaults: UserDefaults = .standard) -> KeyboardToolbarLayout {
        guard let data = defaults.data(forKey: key),
              let layout = try? JSONDecoder().decode(KeyboardToolbarLayout.self, from: data) else { return .standard }
        return layout
    }

    /// Saves `layout`; `notify` tells open keyboard bars to rebuild (the bar
    /// itself saves its recents without, as it updates in place).
    public static func save(_ layout: KeyboardToolbarLayout, to defaults: UserDefaults = .standard, notify: Bool = true) {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        defaults.set(data, forKey: key)
        if notify { NotificationCenter.default.post(name: didChange, object: nil) }
    }
}
