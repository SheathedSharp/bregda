import Foundation

public struct BrowserApp: Identifiable, Hashable, Sendable, Codable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let name: String
    public let appURL: URL
    public let supportsProfiles: Bool
    public let chromiumDataSubpath: String?
    public var defaultProfileDirectory: String?
    public let isKnownBrowser: Bool

    public init(
        bundleIdentifier: String,
        name: String,
        appURL: URL,
        supportsProfiles: Bool,
        chromiumDataSubpath: String?,
        defaultProfileDirectory: String? = nil,
        isKnownBrowser: Bool = true
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.appURL = appURL
        self.supportsProfiles = supportsProfiles
        self.chromiumDataSubpath = chromiumDataSubpath
        self.defaultProfileDirectory = defaultProfileDirectory
        self.isKnownBrowser = isKnownBrowser
    }
}