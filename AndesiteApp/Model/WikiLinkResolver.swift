import Foundation

/// Finds the document a `[[wiki link]]` points to, the way Obsidian does:
/// the `|display` and `#heading` parts are ignored and `.md` is optional.
/// A bare name matches any document with that file name, preferring one in
/// the linking document's folder, then the shortest path; a target with a
/// `/` matches the end of a path. Case does not matter.
nonisolated enum WikiLinkResolver {
    /// The vault-relative path the link names, without `.md`, or nil if empty.
    static func linkPath(_ target: String) -> String? {
        var name = Substring(target)
        if let bar = name.firstIndex(of: "|") { name = name[..<bar] }
        if let hash = name.firstIndex(of: "#") { name = name[..<hash] }
        var path = name.trimmingCharacters(in: .whitespaces)
        while path.hasPrefix("/") { path.removeFirst() }
        if path.lowercased().hasSuffix(".md") { path.removeLast(3) }
        return path.isEmpty ? nil : path
    }

    /// The path of the document `target` resolves to, from `paths`, linked
    /// from the document at `sourcePath`.
    static func resolve(_ target: String, in paths: [String], from sourcePath: String?) -> String? {
        guard let wanted = linkPath(target)?.lowercased() else { return nil }
        let markdown = paths.filter { $0.lowercased().hasSuffix(".md") }
        let candidates = markdown.filter { path in
            let stem = String(path.dropLast(3)).lowercased()
            return stem == wanted || stem.hasSuffix("/" + wanted)
        }
        let sourceFolder = sourcePath.map(folder) ?? ""
        return candidates.min { a, b in
            let aLocal = folder(a) == sourceFolder, bLocal = folder(b) == sourceFolder
            if aLocal != bLocal { return aLocal }
            return a.count != b.count ? a.count < b.count : a < b
        }
    }

    /// The file an embed (`![[image.png]]`, `![[image.png|300]]`) names,
    /// from `paths`: an exact path, or any file of that name, preferring
    /// the embedding document's folder, then the shortest path.
    static func resolveAttachment(_ target: String, in paths: [String], from sourcePath: String?) -> String? {
        var name = Substring(target)
        if let bar = name.firstIndex(of: "|") { name = name[..<bar] }
        if let hash = name.firstIndex(of: "#") { name = name[..<hash] }
        var wanted = name.trimmingCharacters(in: .whitespaces).lowercased()
        while wanted.hasPrefix("/") { wanted.removeFirst() }
        guard !wanted.isEmpty else { return nil }
        let candidates = paths.filter { path in
            let lower = path.lowercased()
            return lower == wanted || lower.hasSuffix("/" + wanted)
        }
        let sourceFolder = sourcePath.map(folder) ?? ""
        return candidates.min { a, b in
            let aLocal = folder(a) == sourceFolder, bLocal = folder(b) == sourceFolder
            if aLocal != bLocal { return aLocal }
            return a.count != b.count ? a.count < b.count : a < b
        }
    }

    private static func folder(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }
}
