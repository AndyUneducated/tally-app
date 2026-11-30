import EventLogCore
import Foundation
import Observation
import SwiftUI

/// The three global switches of spec 7.2, as the app reads and writes them. Stored in the App
/// Group's defaults so the widget can read them; under tests and UI tests in a throwaway suite,
/// so a run never sees (or leaves) the owner's settings.
@MainActor @Observable
final class AdvancedSettingsModel {
    private(set) var features: AdvancedFeatures
    /// Told after every change (the reminders are re-planned).
    @ObservationIgnored var didChange: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = AdvancedSettingsModel.appDefaults) {
        self.defaults = defaults
        features = AdvancedFeatures(defaults: defaults)
    }

    func set(_ keyPath: WritableKeyPath<AdvancedFeatures, Bool>, _ on: Bool) {
        guard features[keyPath: keyPath] != on else { return }
        features[keyPath: keyPath] = on
        features.save(to: defaults)
        didChange()
    }

    func binding(_ keyPath: WritableKeyPath<AdvancedFeatures, Bool>) -> Binding<Bool> {
        Binding(get: { self.features[keyPath: keyPath] }, set: { self.set(keyPath, $0) })
    }

    /// The App Group suite; a volatile suite (emptied once per launch) under tests and UI tests.
    static var appDefaults: UserDefaults { AppEnvironment.advancedDefaults }
}

extension EnvironmentValues {
    /// The switches, for views without the home model (the entry sheet, the tray's field list).
    @Entry var advancedFeatures = AdvancedFeatures.off
}
