import EventLogCore
import SwiftUI

/// "More": the project's color (ten), then `extra` (the advanced options whose global switch is
/// on; nothing otherwise).
struct ProjectAppearanceSection<Extra: View>: View {
    @Binding var colorIndex: Int
    @ViewBuilder var extra: Extra

    private let columns = [GridItem(.adaptive(minimum: 44), spacing: 6)]

    var body: some View {
        Section("More") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Color").scaledFont(13, relativeTo: .footnote).foregroundStyle(Theme.textSecondary)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(0..<ProjectService.paletteCount, id: \.self) { index in
                        Button { colorIndex = index } label: {
                            Circle().fill(Theme.projectColor(index))
                                .frame(width: 28, height: 28)
                                .overlay {
                                    if colorIndex == index {
                                        Image(systemName: "checkmark").scaledFont(12, weight: .bold, relativeTo: .caption).foregroundStyle(Theme.onSelected)
                                    }
                                }
                                .frame(width: 44, height: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text(LocalizedStringKey(ProjectAppearance.colorNameKey(index))))   // "Indigo", …
                        .accessibilityAddTraits(colorIndex == index ? .isSelected : [])
                        .accessibilityIdentifier("color-\(index)")
                    }
                }
            }
            .listRowBackground(Theme.tile)

            extra
        }
    }
}
