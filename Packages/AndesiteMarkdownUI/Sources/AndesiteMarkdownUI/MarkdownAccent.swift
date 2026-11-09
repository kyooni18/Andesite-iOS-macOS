import SwiftUI

public extension EnvironmentValues {
    /// The colour the editor uses for its own accents, such as `#tag` pills.
    /// nil follows the system accent colour.
    @Entry var markdownAccentColor: Color? = nil
}
