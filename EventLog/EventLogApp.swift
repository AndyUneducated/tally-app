import SwiftUI
import SwiftData
import EventLogCore

@main
struct EventLogApp: App {
    var body: some Scene {
        WindowGroup {
            Text("EventLog")
        }
        .modelContainer(try! Store.container())
    }
}
