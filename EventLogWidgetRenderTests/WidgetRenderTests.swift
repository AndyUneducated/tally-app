#if DEBUG
import Foundation
import SwiftUI
import Testing
import UIKit
import WidgetKit

/// Renders every widget family's view to PNG with `ImageRenderer`, so the widgets can be looked
/// at without a home screen: small, medium (four projects, one with required fields), lock screen
/// rectangular and circular, light and dark. Files go to `SCREENSHOT_DIR/screens-0.6` (set
/// `TEST_RUNNER_SCREENSHOT_DIR`), else a temporary folder. The system's widget container is
/// approximated: a rounded tile in the container colour, the standard 16 pt content margins for
/// home screen widgets, none for the lock screen (shown full colour, not vibrant).
@MainActor
struct WidgetRenderTests {
    private static let projects = [
        WidgetProject(id: UUID(), name: "Headache", symbolName: "bolt.fill", daysSinceLast: 3, needsDetails: false),
        WidgetProject(id: UUID(), name: "Run", symbolName: nil, daysSinceLast: 0, needsDetails: false),
        WidgetProject(id: UUID(), name: "Blood pressure", symbolName: nil, daysSinceLast: nil, needsDetails: true),
        WidgetProject(id: UUID(), name: "Physical therapy session", symbolName: "figure.walk", daysSinceLast: 12, needsDetails: false),
    ]

    /// iPhone 17 (402 pt wide) widget sizes.
    private enum Size {
        static let small = CGSize(width: 170, height: 170)
        static let medium = CGSize(width: 364, height: 170)
        static let rectangular = CGSize(width: 172, height: 76)
        static let circular = CGSize(width: 76, height: 76)
    }

    private var folder: URL {
        let base = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("EventLogScreens")
        return base.appendingPathComponent("screens-0.6")
    }

    private func save<V: View>(_ view: V, size: CGSize, home: Bool, dark: Bool, name: String) throws {
        let scheme: ColorScheme = dark ? .dark : .light
        let container = dark ? Color(white: 0.17) : Color(white: 0.96)
        let framed = view
            .padding(home ? 16 : 0)
            .frame(width: size.width, height: size.height)
            .background(home ? container : .clear, in: RoundedRectangle(cornerRadius: home ? 22 : size.height / 2))
            .padding(12)
            .background(dark ? Color.black : Color(red: 0.55, green: 0.7, blue: 0.9))   // a wallpaper behind it
            .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: framed)
        renderer.scale = 3
        let image = try #require(renderer.uiImage, "\(name) renders")
        #expect(image.size.width > size.width && image.size.height > size.height)
        let data = try #require(image.pngData())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent("12-widget-\(name).png"))
    }

    @Test func everyFamilyRenders() throws {
        for dark in [false, true] {
            let tag = dark ? "dark" : "light"
            try save(ProjectWidgetFace(project: Self.projects[0], family: .systemSmall),
                     size: Size.small, home: true, dark: dark, name: "small-\(tag)")
            try save(ProjectWidgetFace(project: Self.projects[2], family: .systemSmall),
                     size: Size.small, home: true, dark: dark, name: "small-required-\(tag)")
            try save(ProjectWidgetFace(project: Self.projects[3], family: .systemSmall),
                     size: Size.small, home: true, dark: dark, name: "small-long-\(tag)")
            try save(MediumWidgetView(entry: ProjectWidgetEntry(date: .now, projects: Self.projects)),
                     size: Size.medium, home: true, dark: dark, name: "medium-\(tag)")
            try save(MediumWidgetView(entry: ProjectWidgetEntry(date: .now, projects: Array(Self.projects.prefix(3)))),
                     size: Size.medium, home: true, dark: dark, name: "medium-three-\(tag)")
        }
        // Lock screen: always over a wallpaper, white content.
        try save(ProjectWidgetFace(project: Self.projects[0], family: .accessoryRectangular),
                 size: Size.rectangular, home: false, dark: true, name: "rectangular")
        try save(ProjectWidgetFace(project: Self.projects[2], family: .accessoryRectangular),
                 size: Size.rectangular, home: false, dark: true, name: "rectangular-required")
        try save(ProjectWidgetFace(project: Self.projects[0], family: .accessoryCircular),
                 size: Size.circular, home: false, dark: true, name: "circular")
        try save(ProjectWidgetFace(project: Self.projects[1], family: .accessoryCircular),
                 size: Size.circular, home: false, dark: true, name: "circular-initial")
        try save(ProjectWidgetFace(project: Self.projects[2], family: .accessoryCircular),
                 size: Size.circular, home: false, dark: true, name: "circular-never")
    }
}
#endif
