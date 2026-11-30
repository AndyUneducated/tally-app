import SwiftUI
import WidgetKit

/// Small, lock screen rectangular and circular: one project, configurable.
struct EventLogWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "EventLogWidget", intent: SelectProjectIntent.self, provider: SingleProjectProvider()) { entry in
            ProjectWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Quick log")
        .description("Log a project with one tap.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

/// Medium: up to four projects, configurable.
struct EventLogMultiWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "EventLogMultiWidget", intent: SelectProjectsIntent.self, provider: MultiProjectProvider()) { entry in
            MediumWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Quick log, four projects")
        .description("Log up to four projects with one tap each.")
        .supportedFamilies([.systemMedium])
    }
}

@main
struct EventLogWidgetBundle: WidgetBundle {
    var body: some Widget {
        EventLogWidget()
        EventLogMultiWidget()
    }
}
