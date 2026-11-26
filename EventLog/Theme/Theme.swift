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
    /// At least 4.5:1 on the tile and the page background in both appearances.
    static let textMuted = Color("TextMuted")
    /// Placeholder text in empty boxes.
    static let textPlaceholder = Color("TextPlaceholder")
    /// An empty day in a tile's week strip: about 3:1 against the tile.
    static let dotOff = Color("DotOff")
    /// An unselected chip inside a card, and its 1 pt border.
    static let chipFill = Color("ChipFill")
    static let chipBorder = Color("ChipBorder")
    static let toastBackground = Color("ToastBackground")
    static let toastForeground = Color("ToastForeground")
    static let toastAccent = Color("ToastAccent")
    /// The checkmark on a chosen color swatch.
    static let onSelected = Color("OnSelected")
    static let danger = Color("Danger")

    /// Corner radii, one system for every screen: tiles and cards moderately rounded, chips smaller.
    /// (System `List` sections keep the system's own radius.)
    enum Radius {
        static let tile: CGFloat = 18
        static let card: CGFloat = 14
        static let toast: CGFloat = 14
        static let chip: CGFloat = 10
    }

    /// The fill of a chosen chip: the project's identity color at low opacity, under a 1 pt border
    /// and text in the identity color itself.
    static let selectedFillOpacity: Double = 0.18

    /// Ten project colors (`Project0`...`Project9`), matching `ProjectService.paletteCount`.
    static func projectColor(_ index: Int) -> Color {
        let count = 10
        return Color("Project\(((index % count) + count) % count)")
    }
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

    /// The big monospaced number (26 pt at the default text size), scaling with Dynamic Type.
    func scaledNumberFont(_ size: CGFloat = 26) -> some View {
        scaledFont(size, weight: .semibold, design: .monospaced, relativeTo: .title)
    }
}

extension View {
    /// At least 44 × 44 pt of hit area. Apply it to a button's *label* (or inside a
    /// `ButtonStyle`): applied to the `Button` from outside it only changes the layout, not what
    /// can be tapped. Text-only buttons use `.buttonStyle(.textTarget)`, which does this.
    func minimumTapTarget() -> some View {
        frame(minWidth: 44, minHeight: 44).contentShape(.rect)
    }

    /// A card: tile fill, card radius, 1 pt border.
    func cardBackground() -> some View {
        background(Theme.tile, in: .rect(cornerRadius: Theme.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Theme.tileBorder, lineWidth: 1))
    }
}

/// A text-only button ("Set", "Clear", "Reorder", "Restore") whose hit area is at least
/// 44 × 44 pt. Tinted with the accent color by default; `tinted: false` keeps the surrounding
/// foreground style (for a neutral control).
struct TextTargetButtonStyle: ButtonStyle {
    var tinted = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(tinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.foreground))
            .opacity(configuration.isPressed ? 0.5 : 1)
            .minimumTapTarget()
    }
}

extension ButtonStyle where Self == TextTargetButtonStyle {
    static var textTarget: TextTargetButtonStyle { TextTargetButtonStyle() }
    static var neutralTextTarget: TextTargetButtonStyle { TextTargetButtonStyle(tinted: false) }
}

/// The one primary action of a sheet ("Done", "Log"): prominent but neutral, the inverse of the
/// page like the toast. The label is `background` on a `textPrimary` fill: 17.0:1 in light
/// (#F3F3F5 on #111114) and 17.6:1 in dark (#0B0B0D on #F2F2F7). Never the project color, which
/// cannot carry white text in every palette entry.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButton(configuration: configuration)
    }

    private struct PrimaryButton: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .fontWeight(.semibold)
                .foregroundStyle(Theme.background)
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: 36)
                .background(Theme.textPrimary, in: .capsule)
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
                .contentShape(.capsule)
        }
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}
