import Testing
@testable import Andesite

struct EditorFontsTests {
    @Test func aFontOutsideThePresetsIsCustomExceptTheMacDefaults() {
        let presets = EditorFonts.text
        #expect(!EditorFonts.isCustom("", presets: presets))
        #expect(!EditorFonts.isCustom("Georgia", presets: presets))
        #expect(!EditorFonts.isCustom("SF Pro", presets: presets))
        #expect(EditorFonts.isCustom("Times New Roman", presets: presets))
        #expect(EditorFonts.resolved("SF Pro").isEmpty)
    }
}
