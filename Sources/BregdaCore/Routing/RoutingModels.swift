import Foundation

public enum LinkOrigin: String, Codable, Sendable, Equatable {
    case externalClick
    case activeBrowserTab
    case clipboard
    case bregdaScheme
    case manual
}

public enum BrowserSourceClassifier {
    private static let pwaPrefixToHostBrowser: [(prefix: String, hostBundleID: String)] = [
        ("com.google.Chrome.canary.app.", "com.google.Chrome.canary"),
        ("com.google.Chrome.beta.app.", "com.google.Chrome.beta"),
        ("com.google.Chrome.app.", "com.google.Chrome"),
        ("com.microsoft.edgemac.app.", "com.microsoft.edgemac"),
        ("com.brave.Browser.app.", "com.brave.Browser"),
        ("com.vivaldi.Vivaldi.app.", "com.vivaldi.Vivaldi"),
        ("org.chromium.Chromium.app.", "org.chromium.Chromium"),
        ("com.apple.Safari.WebApp.", "com.apple.Safari"),
    ]

    public static func hostBrowserBundleID(for bundleIdentifier: String?) -> String? {
        guard let raw = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return nil }

        if KnownBrowsers.info(for: raw) != nil {
            return raw
        }

        for entry in pwaPrefixToHostBrowser where raw.hasPrefix(entry.prefix) {
            return entry.hostBundleID
        }

        return nil
    }

    /// Chrome & Chromium PWA bundle IDs encode the owning profile directory before the app hash,
    /// e.g. `com.google.Chrome.app.Profile_1-abc...` or `com.google.Chrome.app.Default-abc...`.
    public static func inferredProfileDirectory(for bundleIdentifier: String?) -> String? {
        guard let raw = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return nil }

        for entry in pwaPrefixToHostBrowser {
            guard entry.hostBundleID != "com.apple.Safari", raw.hasPrefix(entry.prefix) else { continue }
            let suffix = String(raw.dropFirst(entry.prefix.count))
            guard let dash = suffix.firstIndex(of: "-") else { return nil }
            let token = String(suffix[..<dash])
            if token == "Default" {
                return "Default"
            }
            if token.hasPrefix("Profile_") {
                let numberPart = token.dropFirst("Profile_".count)
                if !numberPart.isEmpty, numberPart.allSatisfy(\.isNumber) {
                    return "Profile \(numberPart)"
                }
            }
            if token.hasPrefix("Profile ") {
                let numberPart = token.dropFirst("Profile ".count)
                if !numberPart.isEmpty, numberPart.allSatisfy(\.isNumber) {
                    return token
                }
            }
            return nil
        }

        return nil
    }

    public static func isWebAppBundleID(_ bundleIdentifier: String?) -> Bool {
        guard let raw = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return false }
        return pwaPrefixToHostBrowser.contains { raw.hasPrefix($0.prefix) }
    }
}

public struct LinkSourceContext: Equatable, Sendable {
    public let bundleIdentifier: String?
    public let appName: String?
    public let origin: LinkOrigin

    public init(
        bundleIdentifier: String? = nil,
        appName: String? = nil,
        origin: LinkOrigin = .externalClick
    ) {
        let trimmedID = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = appName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bundleIdentifier = trimmedID?.isEmpty == true ? nil : trimmedID
        self.appName = trimmedName?.isEmpty == true ? nil : trimmedName
        self.origin = origin
    }

    public var inferredHostBrowserBundleID: String? {
        BrowserSourceClassifier.hostBrowserBundleID(for: bundleIdentifier)
    }

    public var inferredProfileDirectory: String? {
        BrowserSourceClassifier.inferredProfileDirectory(for: bundleIdentifier)
    }

    public var isFromWebApp: Bool {
        BrowserSourceClassifier.isWebAppBundleID(bundleIdentifier)
    }

    public var displayBadge: String? {
        switch origin {
        case .activeBrowserTab:
            if let appName {
                return "\(appName) Tab"
            }
            if let hostID = inferredHostBrowserBundleID, let info = KnownBrowsers.info(for: hostID) {
                return "\(info.displayName) Tab"
            }
            return "Active Tab"
        case .clipboard:
            return "Clipboard"
        case .bregdaScheme:
            if let appName {
                return "From \(appName)"
            }
            return "Handoff"
        case .externalClick:
            if let appName {
                return "From \(appName)"
            }
            if let hostID = inferredHostBrowserBundleID, let info = KnownBrowsers.info(for: hostID) {
                return "From \(info.displayName)"
            }
            return nil
        case .manual:
            return nil
        }
    }
}

public enum InBrowserLinkBehavior: String, CaseIterable, Codable, Sendable, Equatable {
    case returnToSourceBrowser
    case preferOtherBrowser
    case ask

    public var displayName: String {
        switch self {
        case .returnToSourceBrowser:
            return "Auto-return to same browser"
        case .preferOtherBrowser:
            return "Open picker, pre-select another browser"
        case .ask:
            return "Always open picker"
        }
    }

    public var summary: String {
        switch self {
        case .returnToSourceBrowser:
            return "Automatically route links clicked inside a browser or Web App back to it with a Warp HUD."
        case .preferOtherBrowser:
            return "Show the picker with another browser pre-selected so Enter hands off across browsers."
        case .ask:
            return "Always present the full Bregda picker with your default browser order."
        }
    }
}

public enum MotionStyle: String, CaseIterable, Codable, Sendable, Equatable {
    case expressive
    case subtle
    case off

    public var displayName: String {
        switch self {
        case .expressive:
            return "Expressive"
        case .subtle:
            return "Subtle"
        case .off:
            return "Off"
        }
    }

    public var summary: String {
        switch self {
        case .expressive:
            return "Full Portal Morph & Dynamic Capsule — Spotlight folds into a sculpted departure pill and lifts effortlessly away."
        case .subtle:
            return "Shorter, tighter transitions with minimal travel distance."
        case .off:
            return "Instant cuts with no morph or HUD transitions."
        }
    }
}

public enum RoutingAction: Codable, Sendable, Equatable, Hashable {
    case openInBrowser(bundleID: String, profileDirectory: String?)
    case returnToSourceBrowser
    case alwaysAsk
}

public enum DomainPatternMatcher {
    /// Normalizes user input such as `https://GitHub.com/apple/swift`, `*.Acme.Dev:8080`, or ` localhost `
    /// into a clean lowercase host pattern (`github.com`, `*.acme.dev`, `localhost`).
    public static func normalize(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return nil }

        if value == "*" {
            return "*"
        }

        if let schemeRange = value.range(of: "://") {
            value = String(value[schemeRange.upperBound...])
        }

        if let slashIndex = value.firstIndex(where: { "/?#".contains($0) }) {
            value = String(value[..<slashIndex])
        }

        if let atIndex = value.lastIndex(of: "@") {
            value = String(value[value.index(after: atIndex)...])
        }

        if let colonIndex = value.firstIndex(of: ":"), !value.hasPrefix("[") {
            value = String(value[..<colonIndex])
        }

        let hasWildcardPrefix = value.hasPrefix("*.")
        if hasWildcardPrefix {
            value = String(value.dropFirst(2))
        }

        while value.hasPrefix(".") { value.removeFirst() }
        while value.hasSuffix(".") { value.removeLast() }

        guard !value.isEmpty,
              !value.contains(where: { $0.isWhitespace }),
              !value.contains("..")
        else { return nil }

        return hasWildcardPrefix ? "*.\(value)" : value
    }

    public static func matches(host: String?, pattern: String) -> Bool {
        guard let normalizedPattern = normalize(pattern),
              let rawHost = host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !rawHost.isEmpty
        else { return false }

        var cleanHost = rawHost
        while cleanHost.hasSuffix(".") { cleanHost.removeLast() }
        guard !cleanHost.isEmpty else { return false }

        if normalizedPattern == "*" {
            return true
        }

        if normalizedPattern.hasPrefix("*.") {
            let suffix = String(normalizedPattern.dropFirst(2))
            return cleanHost.hasSuffix(".\(suffix)") && cleanHost.count > suffix.count + 1
        }

        return cleanHost == normalizedPattern || cleanHost.hasSuffix(".\(normalizedPattern)")
    }
}

public struct RoutingRule: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: UUID
    public var isEnabled: Bool
    public var sourceAppBundleID: String?
    public var sourceAppName: String?
    public var domainPattern: String?
    public var action: RoutingAction

    public init(
        id: UUID = UUID(),
        isEnabled: Bool = true,
        sourceAppBundleID: String? = nil,
        sourceAppName: String? = nil,
        domainPattern: String? = nil,
        action: RoutingAction
    ) {
        self.id = id
        self.isEnabled = isEnabled
        let trimmedSource = sourceAppBundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sourceAppBundleID = trimmedSource?.isEmpty == true ? nil : trimmedSource
        let trimmedName = sourceAppName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sourceAppName = trimmedName?.isEmpty == true ? nil : trimmedName
        self.domainPattern = domainPattern.flatMap(DomainPatternMatcher.normalize)
        self.action = action
    }

    public var hasMatcher: Bool {
        sourceAppBundleID != nil || domainPattern != nil
    }

    public func matches(url: URL, source: LinkSourceContext) -> Bool {
        guard isEnabled, hasMatcher else { return false }

        if let expectedSourceID = sourceAppBundleID {
            let directMatch = source.bundleIdentifier == expectedSourceID
            let hostBrowserMatch = source.inferredHostBrowserBundleID == expectedSourceID
            guard directMatch || hostBrowserMatch else { return false }
        }

        if let pattern = domainPattern {
            guard DomainPatternMatcher.matches(host: url.host, pattern: pattern) else { return false }
        }

        return true
    }

    public var conditionSummary: String {
        var parts: [String] = []
        if let sourceLabel = sourceAppName ?? sourceAppBundleID.flatMap({ KnownBrowsers.info(for: $0)?.displayName ?? $0 }) {
            parts.append("From \(sourceLabel)")
        }
        if let pattern = domainPattern {
            parts.append(pattern)
        }
        return parts.isEmpty ? "Invalid rule" : parts.joined(separator: " · ")
    }
}
