import EventLogCore
import SwiftUI

/// "More": the project's color (ten) and icon (a set of SF Symbols, or none).
struct ProjectAppearanceSection: View {
    @Binding var colorIndex: Int
    @Binding var symbolName: String?

    static let symbols = [
        "scissors", "cup.and.saucer.fill", "pills.fill", "cross.case.fill", "drop.fill",
        "figure.run", "bed.double.fill", "fork.knife", "pawprint.fill", "book.fill",
        "cart.fill", "heart.fill", "bolt.fill", "flame.fill", "leaf.fill",
        "star.fill", "moon.fill", "sun.max.fill", "car.fill", "house.fill",
    ]

    private let columns = [GridItem(.adaptive(minimum: 44), spacing: 6)]

    /// The project's identity color: the chosen icon wears it, like chosen chips.
    private var tint: Color { Theme.projectColor(colorIndex) }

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
                        .accessibilityLabel(Text(LocalizedStringKey("color.\(index)")))   // "Indigo", "Orange", ...
                        .accessibilityAddTraits(colorIndex == index ? .isSelected : [])
                        .accessibilityIdentifier("color-\(index)")
                    }
                }
            }
            .listRowBackground(Theme.tile)

            VStack(alignment: .leading, spacing: 8) {
                Text("Icon").scaledFont(13, relativeTo: .footnote).foregroundStyle(Theme.textSecondary)
                LazyVGrid(columns: columns, spacing: 8) {
                    iconButton(symbol: nil)
                    ForEach(Self.symbols, id: \.self) { iconButton(symbol: $0) }
                }
            }
            .listRowBackground(Theme.tile)
        }
    }

    private func iconButton(symbol: String?) -> some View {
        let selected = symbolName == symbol
        return Button { symbolName = symbol } label: {
            Group {
                if let symbol { Image(systemName: symbol) } else { Text("None").scaledFont(11, relativeTo: .caption2) }
            }
            .scaledFont(16)
            .foregroundStyle(selected ? tint : Theme.textPrimary)
            .frame(width: 40, height: 40)
            .background(selected ? AnyShapeStyle(tint.opacity(Theme.selectedFillOpacity)) : AnyShapeStyle(Theme.chipFill),
                        in: .rect(cornerRadius: Theme.Radius.chip))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.chip).strokeBorder(selected ? tint : Theme.chipBorder, lineWidth: 1))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(symbol.map { Text(LocalizedStringKey("icon.\($0)")) } ?? Text("None"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("icon-\(symbol ?? "none")")
    }
}
