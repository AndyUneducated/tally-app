import Foundation
import Testing
@testable import EventLogCore

/// The three global switches (spec 7.2): off by default, stored in app-wide defaults, and while a
/// switch is off nothing of its feature is offered anywhere.
struct AdvancedFeaturesTests {
    private func freshDefaults() -> UserDefaults {
        let name = "AdvancedFeaturesTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func everythingIsOffByDefault() {
        let features = AdvancedFeatures(defaults: freshDefaults())
        #expect(features == .off)
        #expect(!features.preciseTime && !features.prediction && !features.relatedProjects)
    }

    @Test func switchesRoundTripThroughDefaults() {
        let defaults = freshDefaults()
        AdvancedFeatures(preciseTime: true, prediction: false, relatedProjects: true).save(to: defaults)
        #expect(AdvancedFeatures(defaults: defaults) == AdvancedFeatures(preciseTime: true, prediction: false, relatedProjects: true))
        #expect(defaults.bool(forKey: AdvancedFeatures.Key.preciseTime))
        #expect(defaults.object(forKey: AdvancedFeatures.Key.prediction) as? Bool == false)
    }

    @Test func withEverythingOffNothingIsOfferedEvenForAProjectThatHadItOn() {
        let off = AdvancedFeatures.off
        #expect(off.editorItems(predictsNext: true).isEmpty)
        #expect(off.editorItems(predictsNext: false).isEmpty)
        #expect(!off.showsTime(tracksTime: true))
        #expect(!off.showsPrediction(predictsNext: true))
        #expect(!off.remindsWhenOverdue(predictsNext: true, reminds: true))
        #expect(!off.showsRelatedProjectsPage)
    }

    @Test func eachSwitchOffersOnlyItsOwnItems() {
        let time = AdvancedFeatures(preciseTime: true, prediction: false, relatedProjects: false)
        #expect(time.editorItems(predictsNext: true) == [.trackTime])
        #expect(time.showsTime(tracksTime: true))
        #expect(!time.showsTime(tracksTime: false))
        #expect(!time.showsPrediction(predictsNext: true))
        #expect(!time.showsRelatedProjectsPage)

        let prediction = AdvancedFeatures(preciseTime: false, prediction: true, relatedProjects: false)
        #expect(prediction.editorItems(predictsNext: false) == [.predictNext])
        #expect(prediction.editorItems(predictsNext: true) == [.predictNext, .remindWhenOverdue])
        #expect(prediction.showsPrediction(predictsNext: true))
        #expect(!prediction.showsPrediction(predictsNext: false))
        #expect(prediction.remindsWhenOverdue(predictsNext: true, reminds: true))
        #expect(!prediction.remindsWhenOverdue(predictsNext: false, reminds: true), "reminders follow the prediction")
        #expect(!prediction.showsTime(tracksTime: true))

        let related = AdvancedFeatures(preciseTime: false, prediction: false, relatedProjects: true)
        #expect(related.editorItems(predictsNext: true).isEmpty)
        #expect(related.showsRelatedProjectsPage)

        let all = AdvancedFeatures(preciseTime: true, prediction: true, relatedProjects: true)
        #expect(all.editorItems(predictsNext: true) == [.trackTime, .predictNext, .remindWhenOverdue])
    }
}
