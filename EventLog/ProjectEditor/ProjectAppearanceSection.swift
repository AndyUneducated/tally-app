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

    private let columns = [GridItem(.adaptive(minimum: 40), spacing: 8)]

    var body: some View {
        Section("More") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Color").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(0..<ProjectService.paletteCount, id: \.self) { index in
                        Button { colorIndex = index } label: {
                            Circle().fill(Theme.projectColor(index))
                                .frame(width: 28, height: 28)
                                .overlay {
                                    if colorIndex == index {
                                        Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.onSelected)
                                    }
                                }
                                .frame(width: 40, height: 40)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Color \(index + 1)"))
                        .accessibilityAddTraits(colorIndex == index ? .isSelected : [])
                        .accessibilityIdentifier("color-\(index)")
                    }
                }
            }
            .listRowBackground(Theme.tile)

            VStack(alignment: .leading, spacing: 8) {
                Text("Icon").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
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
                if let symbol { Image(systemName: symbol) } else { Text("None").font(.system(size: 11)) }
            }
            .font(.system(size: 16))
            .foregroundStyle(selected ? Theme.onSelected : Theme.textPrimary)
            .frame(width: 40, height: 40)
            .background(selected ? Theme.selected : Theme.background, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(symbol.map { Text(LocalizedStringKey("icon.\($0)")) } ?? Text("None"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("icon-\(symbol ?? "none")")
    }
}
