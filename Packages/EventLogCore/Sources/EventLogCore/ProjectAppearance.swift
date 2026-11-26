import Foundation

/// The icons a project can wear, and the String Catalog keys of the color and icon names that
/// VoiceOver reads. The keys are built as plain strings: an interpolated literal handed to
/// `LocalizedStringKey` would become the key "color.%lld" and never match the catalog.
public enum ProjectAppearance {
    public static let symbols = [
        "scissors", "cup.and.saucer.fill", "pills.fill", "cross.case.fill", "drop.fill",
        "figure.run", "bed.double.fill", "fork.knife", "pawprint.fill", "book.fill",
        "cart.fill", "heart.fill", "bolt.fill", "flame.fill", "leaf.fill",
        "star.fill", "moon.fill", "sun.max.fill", "car.fill", "house.fill",
    ]

    /// "color.0" … "color.9"; any index wraps into the palette the way `Theme.projectColor` does.
    public static func colorNameKey(_ index: Int) -> String {
        let count = ProjectService.paletteCount
        return "color." + String(((index % count) + count) % count)
    }

    /// "icon.bolt.fill" for "bolt.fill".
    public static func iconNameKey(_ symbol: String) -> String {
        "icon." + symbol
    }
}
