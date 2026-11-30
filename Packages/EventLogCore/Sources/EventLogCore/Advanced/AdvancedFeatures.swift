import Foundation

/// The three global switches of spec 7.2, all off by default. Stored in app-wide defaults (the App
/// Group suite, so the widget could read them). While a switch is off its feature leaves no trace:
/// every screen asks these functions what to show, never the per-project flags directly.
public struct AdvancedFeatures: Equatable, Sendable {
    public var preciseTime: Bool
    public var prediction: Bool
    public var relatedProjects: Bool

    public init(preciseTime: Bool = false, prediction: Bool = false, relatedProjects: Bool = false) {
        self.preciseTime = preciseTime
        self.prediction = prediction
        self.relatedProjects = relatedProjects
    }

    public static let off = AdvancedFeatures()

    public enum Key {
        public static let preciseTime = "advanced.preciseTime"
        public static let prediction = "advanced.prediction"
        public static let relatedProjects = "advanced.relatedProjects"
    }

    /// A missing key reads as off.
    public init(defaults: UserDefaults) {
        self.init(preciseTime: defaults.bool(forKey: Key.preciseTime),
                  prediction: defaults.bool(forKey: Key.prediction),
                  relatedProjects: defaults.bool(forKey: Key.relatedProjects))
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(preciseTime, forKey: Key.preciseTime)
        defaults.set(prediction, forKey: Key.prediction)
        defaults.set(relatedProjects, forKey: Key.relatedProjects)
    }

    // MARK: - What the screens show

    /// The per-project options in the project editor's "More" section.
    public enum EditorItem: Equatable, Sendable {
        case trackTime, predictNext, remindWhenOverdue
    }

    /// In this order. "Remind me when overdue" only once the project predicts.
    public func editorItems(predictsNext: Bool) -> [EditorItem] {
        var items: [EditorItem] = []
        if preciseTime { items.append(.trackTime) }
        if prediction {
            items.append(.predictNext)
            if predictsNext { items.append(.remindWhenOverdue) }
        }
        return items
    }

    /// History rows, the entry sheet's "Time" row and the hour-of-day chart.
    public func showsTime(tracksTime: Bool) -> Bool { preciseTime && tracksTime }

    /// The detail page's "Usually every ~N days" card.
    public func showsPrediction(predictsNext: Bool) -> Bool { prediction && predictsNext }

    /// Whether an overdue reminder may be scheduled for a project.
    public func remindsWhenOverdue(predictsNext: Bool, reminds: Bool) -> Bool { prediction && predictsNext && reminds }

    /// The "Related projects" row in Settings.
    public var showsRelatedProjectsPage: Bool { relatedProjects }
}
