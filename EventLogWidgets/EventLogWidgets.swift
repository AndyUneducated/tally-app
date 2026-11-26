import WidgetKit
import SwiftUI

struct PlaceholderEntry: TimelineEntry {
    let date: Date
}

struct PlaceholderProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlaceholderEntry { PlaceholderEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (PlaceholderEntry) -> Void) {
        completion(PlaceholderEntry(date: .now))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PlaceholderEntry>) -> Void) {
        completion(Timeline(entries: [PlaceholderEntry(date: .now)], policy: .never))
    }
}

struct EventLogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "EventLogWidget", provider: PlaceholderProvider()) { _ in
            Text("EventLog")
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("EventLog")
        .description("Placeholder widget.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct EventLogWidgetBundle: WidgetBundle {
    var body: some Widget {
        EventLogWidget()
    }
}
