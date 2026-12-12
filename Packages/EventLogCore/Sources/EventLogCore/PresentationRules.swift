import Foundation

/// How tall the details sheet opens.
public enum EntrySheetSizing {
    /// A short form (four active fields or fewer) opens at medium height; the large detent stays
    /// available by dragging. Longer forms open large.
    public static func startsAtMedium(activeFieldCount: Int) -> Bool {
        activeFieldCount <= 4
    }
}

/// The link a widget opens when its project cannot be logged with one tap (it has required
/// fields): `tally://log?project=<uuid>`. The app answers by asking for the required fields.
public enum LogLink {
    public static let scheme = "tally"

    public static func url(projectID: UUID) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "log"
        components.queryItems = [URLQueryItem(name: "project", value: projectID.uuidString)]
        return components.url!
    }

    /// The project of a log link; nil for any other URL.
    public static func projectID(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == scheme, url.host()?.lowercased() == "log",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "project" })?.value
        else { return nil }
        return UUID(uuidString: value)
    }
}
