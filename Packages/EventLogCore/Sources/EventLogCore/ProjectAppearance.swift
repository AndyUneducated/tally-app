import Foundation

/// The String Catalog keys of the color names that VoiceOver reads. The keys are built as plain strings: an interpolated literal handed to
/// `LocalizedStringKey` would become the key "color.%lld" and never match the catalog.
public enum ProjectAppearance {
    /// "color.0" … "color.9"; any index wraps into the palette the way `Theme.projectColor` does.
    public static func colorNameKey(_ index: Int) -> String {
        let count = ProjectService.paletteCount
        return "color." + String(((index % count) + count) % count)
    }
}
