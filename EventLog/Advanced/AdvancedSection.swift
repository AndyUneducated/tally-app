import EventLogCore
import SwiftUI

/// Settings → Advanced (spec 7.2): the three global switches, all off by default, each with a
/// one-line note. These switches are the only trace of the advanced features while they are off;
/// "Related projects" appears under its switch once it is on.
struct AdvancedSection: View {
    let model: HomeModel

    var body: some View {
        let advanced = model.advanced
        Section {
            AdvancedToggle(title: "Precise time", note: "Record the time of day, per project.",
                           isOn: advanced.binding(\.preciseTime), id: "advanced-precise-time")
            AdvancedToggle(title: "Interval prediction and reminders",
                           note: "Estimate when something usually happens next, with an optional reminder.",
                           isOn: advanced.binding(\.prediction), id: "advanced-prediction")
            AdvancedToggle(title: "Related projects", note: "See which projects tend to follow one another.",
                           isOn: advanced.binding(\.relatedProjects), id: "advanced-related")
            if advanced.features.showsRelatedProjectsPage {
                NavigationLink {
                    RelatedProjectsView(model: model)
                } label: {
                    Text("Related projects").foregroundStyle(Theme.textPrimary)
                }
                .listRowBackground(Theme.tile)
                .accessibilityIdentifier("advanced-related-page")
            }
        } header: {
            Text("Advanced")
        } footer: {
            Text("Off by default. Turning a switch off hides its feature again; nothing is deleted.")
        }
    }
}

/// A switch whose label is a title and a one-line note under it.
struct AdvancedToggle: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    @Binding var isOn: Bool
    let id: String

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.textPrimary)
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .listRowBackground(Theme.tile)
        .accessibilityIdentifier(id)
    }
}
