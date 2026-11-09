import CoreGraphics

/// Measurements of the window's top row, shared by the window controls,
/// the sidebar header and the tab strip so they line up.
enum TitleRow {
    static let height: CGFloat = 40
    /// Where the window controls, the header buttons and the tab titles are
    /// centred, from the top. Tabs stand on the row's bottom edge, so this
    /// is the middle of a tab.
    static let centerY: CGFloat = height - tabHeight / 2
    static let tabHeight: CGFloat = 30
    /// Left edge of the close button.
    static let controlsLeading: CGFloat = 20
    /// Room for the window controls, including the gap after them.
    static let controlsWidth: CGFloat = 92
}
