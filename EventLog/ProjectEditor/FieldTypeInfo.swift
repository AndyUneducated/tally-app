import EventLogCore
import SwiftUI

extension FieldType {
    var title: LocalizedStringResource {
        switch self {
        case .number: "Number"
        case .count: "Count"
        case .scale: "Levels"
        case .rating: "Rating"
        case .boolean: "Yes / No"
        case .singleChoice: "Single choice"
        case .multiTag: "Multiple choice"
        case .duration: "Duration"
        case .text: "Text"
        }
    }

    var summary: LocalizedStringResource {
        switch self {
        case .number: "A value with an optional unit, like 38.5 °C"
        case .count: "A whole number you step up or down, like pills taken"
        case .scale: "Ordered levels you name yourself, like mild, medium, severe"
        case .rating: "A rating out of 5 or 10"
        case .boolean: "Yes or no"
        case .singleChoice: "Pick one from a list you define"
        case .multiTag: "Pick any from a list you define"
        case .duration: "Hours and minutes"
        case .text: "A free-form note"
        }
    }
}

/// Step one of adding a field: the nine types, each with a name and a one-line description.
struct FieldTypePicker: View {
    let onPick: (FieldType) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(FieldType.allCases, id: \.self) { type in
                Button { onPick(type) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(type.title)
                            .scaledFont(16, weight: .medium)
                            .foregroundStyle(Theme.textPrimary)
                        Text(type.summary)
                            .scaledFont(13, relativeTo: .footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .listRowBackground(Theme.tile)
                .accessibilityIdentifier("type-\(type.rawValue)")
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(Text("Choose a type"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }
}
