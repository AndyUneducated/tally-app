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

    /// Monospaced, for the big numbers. Scales with Dynamic Type through `scaledFont`.
    static let numberFont: Font = .system(size: 26, weight: .semibold, design: .monospaced)
}

/// A fixed-size font that grows with Dynamic Type: `size` is the point size at the default text
/// size, scaled the way `style` scales. Keeps the designed sizes while honouring large text.
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

extension View {
    func scaledFont(
        _ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default,
        relativeTo style: Font.TextStyle = .body
    ) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design, style: style))
    }

    /// The big monospaced number, at `Theme.numberFont`'s size, scaling with Dynamic Type.
    func scaledNumberFont(_ size: CGFloat = 26) -> some View {
        scaledFont(size, weight: .semibold, design: .monospaced, relativeTo: .title)
    }
}
