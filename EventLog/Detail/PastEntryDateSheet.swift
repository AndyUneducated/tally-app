import EventLogCore
import SwiftUI

/// Picks the day for a back-filled entry. Future days cannot be picked.
struct PastEntryDateSheet: View {
    let onPick: (LocalDay) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(14)
                    .accessibilityIdentifier("past-date-picker")
            }
            .background(Theme.background)
            .navigationTitle("Add a past entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("past-date-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onPick(LocalDay(date: date))
                        dismiss()
                    }
                    .accessibilityIdentifier("past-date-add")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
