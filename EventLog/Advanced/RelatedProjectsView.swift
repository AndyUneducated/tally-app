import EventLogCore
import Observation
import SwiftUI

/// Settings → Related projects (spec 7.2), reachable only while its switch is on. For each window
/// (1, 2, 3 or 7 days) the ten pairs where B most often follows A, compared with how often B
/// shows up anyway (only pairs at least `RelatedProjects.minimumLift` times as likely). Always says that this is correlation, not causation.
struct RelatedProjectsView: View {
    let model: HomeModel

    @State private var window = RelatedProjects.windows[0]
    @State private var loader = RelatedLoader()

    var body: some View {
        List {
            Section {
                Picker("Within", selection: $window) {
                    ForEach(RelatedProjects.windows, id: \.self) { n in
                        Text("related.window \(n)").tag(n)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .accessibilityIdentifier("related-window")
            } footer: {
                Text("How often one project follows another within this many days.")
            }
            results
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Correlation, not causation").foregroundStyle(Theme.textPrimary)
                        Text("related.rules \(RelatedProjects.minimumDays) \(RelatedProjects.minimumSupport)")
                            .font(.footnote)
                            .foregroundStyle(Theme.textMuted)
                    }
                } icon: {
                    Image(systemName: "info.circle").foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.tile)
                .accessibilityIdentifier("related-note")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Related projects")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loader.load(model: model) }
        .accessibilityIdentifier("related-page")
    }

    @ViewBuilder private var results: some View {
        if let analysis = loader.analyses[window] {
            Section {
                if analysis.pairs.isEmpty {
                    Text(analysis.notEnoughData.count >= max(loader.names.count - 1, 1)
                         ? "Not enough data" : "No project clearly follows another in this window.")
                        .foregroundStyle(Theme.textMuted)
                        .listRowBackground(Theme.tile)
                        .accessibilityIdentifier("related-empty")
                }
                ForEach(analysis.pairs) { pair in
                    NavigationLink {
                        RelatedPairView(pair: pair, colors: loader.colors)
                    } label: {
                        RelatedPairRow(pair: pair, colors: loader.colors)
                    }
                    .listRowBackground(Theme.tile)
                    .accessibilityIdentifier("related-row")
                }
            } header: {
                Text("Strongest links")
            }
            let short = analysis.notEnoughData.compactMap { loader.names[$0] }
            if !short.isEmpty {
                Section {
                    Text(verbatim: ListFormatter.localizedString(byJoining: short))
                        .foregroundStyle(Theme.textSecondary)
                        .listRowBackground(Theme.tile)
                } header: {
                    Text("Not enough data")
                } footer: {
                    Text("related.needDays \(RelatedProjects.minimumDays)")
                }
            }
        } else {
            Section { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
        }
    }
}

/// "A → B", then the lift and both percentages.
private struct RelatedPairRow: View {
    let pair: RelatedPair
    let colors: [UUID: Int]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                RelatedPairTitle(pair: pair, colors: colors)
                Text("related.rates \(RelatedFormat.percent(pair.conditional)) \(RelatedFormat.percent(pair.baseline))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer(minLength: 8)
            Text(verbatim: RelatedFormat.lift(pair.lift))
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The two projects with their colors: "● Coffee → ● Headache".
struct RelatedPairTitle: View {
    let pair: RelatedPair
    let colors: [UUID: Int]

    var body: some View {
        HStack(spacing: 6) {
            dot(pair.fromID)
            Text(verbatim: pair.fromName)
            Image(systemName: "arrow.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textMuted)
                .accessibilityLabel(Text("then"))
            dot(pair.toID)
            Text(verbatim: pair.toName)
        }
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(2)
    }

    private func dot(_ id: UUID) -> some View {
        Circle().fill(Theme.projectColor(colors[id] ?? 0)).frame(width: 8, height: 8).accessibilityHidden(true)
    }
}

enum RelatedFormat {
    /// "42%".
    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .toNearestOrAwayFromZero))
    }

    /// "2.4×".
    static func lift(_ value: Double) -> String { number(value) + "×" }

    /// "2.4".
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).rounded(rule: .toNearestOrAwayFromZero))
    }
}

/// Copies the active projects' days on the main actor once, then analyses every window off it.
@MainActor @Observable
final class RelatedLoader {
    private(set) var analyses: [Int: RelatedAnalysis] = [:]
    private(set) var names: [UUID: String] = [:]
    private(set) var colors: [UUID: Int] = [:]

    func load(model: HomeModel) async {
        let projects = model.projects
        names = Dictionary(projects.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        colors = Dictionary(projects.map { ($0.id, $0.colorIndex) }, uniquingKeysWith: { a, _ in a })
        let inputs = projects.map { RelatedInput(id: $0.id, name: $0.name, days: ($0.entries ?? []).map(\.day)) }
        let today = model.today
        analyses = await Task.detached(priority: .userInitiated) {
            var result: [Int: RelatedAnalysis] = [:]
            for n in RelatedProjects.windows { result[n] = RelatedProjects.analyze(inputs, window: n, today: today) }
            return result
        }.value
    }
}
