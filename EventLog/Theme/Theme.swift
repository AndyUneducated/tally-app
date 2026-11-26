import SwiftUI

/// Semantic colors and fonts. Every color lives in `Assets.xcassets` with a light and a dark value;
/// views never use raw colors.
enum Theme {
    static let background = Color("Background")
    static let tile = Color("Tile")
    static let tileBorder = Color("TileBorder")
    static let tileDash = Color("TileDash")
    static let textPrimary = Color("TextPrimary")
    static let textSecondary = Color("TextSecondary")
    static let textMuted = Color("TextMuted")
    static let dotOff = Color("DotOff")
    static let toastBackground = Color("ToastBackground")
    static let toastForeground = Color("ToastForeground")
    static let toastAccent = Color("ToastAccent")
    /// A chosen chip or button in the entry sheets, and the text on it.
    static let selected = Color("Selected")
    static let onSelected = Color("OnSelected")
    static let danger = Color("Danger")

    /// Ten project colors (`Project0`...`Project9`), matching `ProjectService.paletteCount`.
    static func projectColor(_ index: Int) -> Color {
        let count = 10
        return Color("Project\(((index % count) + count) % count)")
    }

    /// Monospaced, for the big numbers.
    static let numberFont: Font = .system(size: 26, weight: .semibold, design: .monospaced)
}
