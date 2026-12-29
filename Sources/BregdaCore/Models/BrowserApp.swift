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
    /// Nil for browsers and other apps that receive web URLs directly.
    public let nativeSchemes: Set<String>?

    public var isNativeHandler: Bool { nativeSchemes != nil }

    public init(
        bundleIdentifier: String,
        name: String,
        appURL: URL,
        supportsProfiles: Bool,
        chromiumDataSubpath: String?,
        defaultProfileDirectory: String? = nil,
        isKnownBrowser: Bool = true,
        nativeSchemes: Set<String>? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.appURL = appURL
        self.supportsProfiles = supportsProfiles
        self.chromiumDataSubpath = chromiumDataSubpath
        self.defaultProfileDirectory = defaultProfileDirectory
        self.isKnownBrowser = isKnownBrowser
        self.nativeSchemes = nativeSchemes
    }

    func launchURL(for url: URL) -> URL? {
        guard let nativeSchemes else { return url }
        return URLHandlerRegistry.builtIn.transform(url, for: nativeSchemes)
    }
}
