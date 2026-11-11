import Foundation
import Testing
@testable import Andesite

@MainActor @Suite struct VaultSettingsTests {
    @Test func incomingSettingsApplyWithoutReopeningAndKeepPendingLocalChanges() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let suite = "VaultSettingsTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        defaults.set("green", forKey: "accentColor")
        defaults.set("device-only", forKey: "serverAccount")
        let settings = VaultSettings(defaults: defaults)
        settings.attach(to: root)
        var writes = 0
        settings.onWrite = { writes += 1 }
        let file = VaultSettings.fileURL(in: root)
        try JSONSerialization.data(withJSONObject: ["accentColor": "pink", "editorFontSize": 18, "futurePreference": true])
            .write(to: file, options: .atomic)
        settings.reload()
        #expect(defaults.string(forKey: "accentColor") == "pink")
        #expect(defaults.integer(forKey: "editorFontSize") == 18)
        #expect(defaults.string(forKey: "serverAccount") == "device-only")
        #expect(writes == 0) // Receiving preferences must not echo a write.

        defaults.set("blue", forKey: "accentColor")
        try JSONSerialization.data(withJSONObject: ["accentColor": "pink", "editorFontSize": 24, "futurePreference": true])
            .write(to: file, options: .atomic)
        settings.reload()
        #expect(defaults.string(forKey: "accentColor") == "blue")
        #expect(defaults.integer(forKey: "editorFontSize") == 24)
        settings.flush()
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(saved["accentColor"] as? String == "blue")
        #expect(saved["editorFontSize"] as? Int == 24)
        #expect(saved["futurePreference"] as? Bool == true)
        #expect(saved["serverAccount"] == nil)
        #expect(writes == 1)
        settings.attach(to: nil)
    }

    @Test func immediateFlushMergesDiskChangesBeforeDefaultsNotificationArrives() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let suite = "VaultSettingsTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        defaults.set(16, forKey: "editorFontSize")
        let settings = VaultSettings(defaults: defaults)
        settings.attach(to: root)
        let file = VaultSettings.fileURL(in: root)
        defaults.set(20, forKey: "editorFontSize")
        try JSONSerialization.data(withJSONObject: ["editorFontSize": 16, "treeReversed": true])
            .write(to: file, options: .atomic)
        settings.flush()
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(saved["editorFontSize"] as? Int == 20)
        #expect(saved["treeReversed"] as? Bool == true)
        #expect(defaults.bool(forKey: "treeReversed"))
        settings.attach(to: nil)
    }
}
