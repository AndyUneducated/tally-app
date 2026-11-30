import SwiftUI
import WidgetKit

#if DEBUG
private extension ProjectWidgetEntry {
    static let sample = ProjectWidgetEntry(date: .now, projects: [
        WidgetProject(id: UUID(), name: "Headache", symbolName: "bolt.fill", daysSinceLast: 3, needsDetails: false),
        WidgetProject(id: UUID(), name: "Run", symbolName: nil, daysSinceLast: 0, needsDetails: false),
        WidgetProject(id: UUID(), name: "Blood pressure", symbolName: nil, daysSinceLast: nil, needsDetails: true),
        WidgetProject(id: UUID(), name: "Coffee", symbolName: "cup.and.saucer.fill", daysSinceLast: 12, needsDetails: false),
    ])
}

#Preview("Small", as: .systemSmall) {
    EventLogWidget()
} timeline: {
    ProjectWidgetEntry.sample
}

#Preview("Medium", as: .systemMedium) {
    EventLogMultiWidget()
} timeline: {
    ProjectWidgetEntry.sample
}

#Preview("Circular", as: .accessoryCircular) {
    EventLogWidget()
} timeline: {
    ProjectWidgetEntry.sample
}

#Preview("Rectangular", as: .accessoryRectangular) {
    EventLogWidget()
} timeline: {
    ProjectWidgetEntry.sample
}
#endif
