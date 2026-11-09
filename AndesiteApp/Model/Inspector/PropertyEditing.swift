import Foundation
import AndesiteCore

/// The kinds of property the inspector edits, matching the types the
/// index gives properties (Obsidian's).
enum PropertyKind: String, CaseIterable, Identifiable {
    case text, number, checkbox, date, datetime, list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: String(localized: "Text")
        case .number: String(localized: "Number")
        case .checkbox: String(localized: "Checkbox")
        case .date: String(localized: "Date")
        case .datetime: String(localized: "Date & Time")
        case .list: String(localized: "List")
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .number: "number"
        case .checkbox: "checkmark.square"
        case .date: "calendar"
        case .datetime: "clock"
        case .list: "list.bullet"
        }
    }

    /// The kind of an indexed property; nil for maps, which aren't edited.
    init?(_ property: NoteProperty) {
        switch property.type {
        case "number": self = .number
        case "checkbox": self = .checkbox
        case "date": self = .date
        case "datetime": self = .datetime
        case "list", "tags": self = .list
        case "text", "null": self = .text
        default: return nil
        }
    }

    /// The value a new property of this kind starts with.
    func initialValue(now: Date = Date()) -> PropertyValue {
        switch self {
        case .text: .text("")
        case .number: .number(0)
        case .checkbox: .bool(false)
        case .date: .date(PropertyFormat.string(from: now, time: false))
        case .datetime: .date(PropertyFormat.string(from: now, time: true))
        case .list: .list([])
        }
    }

    /// `value` converted to this kind, keeping what can be kept.
    func converting(_ value: MetadataValue) -> PropertyValue {
        let text = PropertyFormat.text(value)
        switch self {
        case .text: return .text(text)
        case .number: return .number(Double(text.trimmingCharacters(in: .whitespaces)) ?? 0)
        case .checkbox: return .bool(["true", "yes", "1"].contains(text.lowercased()))
        case .date, .datetime:
            let date = PropertyFormat.date(from: text) ?? Date()
            return .date(PropertyFormat.string(from: date, time: self == .datetime))
        case .list: return .list(PropertyFormat.items(value))
        }
    }
}

/// How property values read and are written back.
enum PropertyFormat {
    /// A value as one line of text (lists joined with commas).
    static func text(_ value: MetadataValue) -> String {
        switch value {
        case .null: ""
        case .bool(let flag): flag ? "true" : "false"
        case .number(let number): number.rounded() == number && abs(number) < 1e15 ? String(Int(number)) : String(number)
        case .text(let text): text
        case .list(let items): items.map(text).joined(separator: ", ")
        case .map: "{…}"
        }
    }

    /// A list's items as text (a single value is a list of one).
    static func items(_ value: MetadataValue) -> [String] {
        switch value {
        case .null: []
        case .list(let items): items.map(text)
        default: [text(value)].filter { !$0.isEmpty }
        }
    }

    static func string(from date: Date, time: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = time ? "yyyy-MM-dd'T'HH:mm" : "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// Reads the ISO dates and times YAML writes ("2024-05-01", "2024-05-01T09:30", with seconds or a zone).
    static func date(from text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        for format in ["yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm",
                       "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        return ISO8601DateFormatter().date(from: trimmed)
    }

    /// The value a property's text field writes: a number field keeps
    /// numbers, anything else stays text.
    static func value(fromText text: String, kind: PropertyKind) -> PropertyValue? {
        switch kind {
        case .number:
            guard let number = Double(text.trimmingCharacters(in: .whitespaces)) else { return nil }
            return .number(number)
        default:
            return .text(text)
        }
    }

    /// `value` as an editable property value, when it is one.
    static func propertyValue(_ value: MetadataValue, kind: PropertyKind) -> PropertyValue? {
        switch (kind, value) {
        case (.text, _): .text(text(value))
        case (.number, .number(let number)): .number(number)
        case (.checkbox, .bool(let flag)): .bool(flag)
        case (.date, _), (.datetime, _): .date(text(value))
        case (.list, _): .list(items(value))
        default: nil
        }
    }
}
