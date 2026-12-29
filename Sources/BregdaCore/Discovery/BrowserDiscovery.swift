import AppKit
import Foundation

public struct BrowserCandidate: Sendable, Hashable {
    public let bundleIdentifier: String
    public let name: String
    public let appURL: URL
    public let nativeSchemes: Set<String>?

    public init(bundleIdentifier: String, name: String, appURL: URL, nativeSchemes: Set<String>? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.appURL = appURL
        self.nativeSchemes = nativeSchemes
    }
}

public struct BrowserDiscoveryResult: Sendable, Equatable {
    public let activeBrowsers: [BrowserApp]
    public let hiddenBrowsers: [BrowserApp]
    public let extraHandlers: [BrowserApp]
    public let pickerCandidates: [BrowserApp]
}

public enum BrowserDiscovery {
    private static let excludedPathFragments = [
        "/Library/Caches/",
        "/ms-playwright/",
        "/node_modules/",
        "/private/tmp/",
        "/tmp/",
    ]

    public static func shouldExclude(bundleIdentifier: String, appURL: URL, ownBundleID: String?) -> Bool {
        if let ownBundleID, bundleIdentifier == ownBundleID { return true }
        if bundleIdentifier == KnownBrowsers.bregdaOwnBundleID { return true }
        if KnownBrowsers.hardExcludedBundleIDs.contains(bundleIdentifier) { return true }

        let lowerID = bundleIdentifier.lowercased()
        if lowerID.contains(".for.testing") || lowerID.contains(".for-testing") {
            return true
        }

        let path = appURL.path
        for fragment in excludedPathFragments {
            if path.contains(fragment) { return true }
        }
        return false
    }

    public static func preferCandidate(_ existing: BrowserCandidate, over challenger: BrowserCandidate) -> BrowserCandidate {
        func score(_ url: URL) -> Int {
            let path = url.path
            if path.hasPrefix("/Applications/") { return 4 }
            if path.contains("/System/") { return 3 }
            if path.contains("/Applications/") { return 2 }
            return 1
        }
        let existingScore = score(existing.appURL)
        let challengerScore = score(challenger.appURL)
        if challengerScore > existingScore { return challenger }
        return existing
    }

    public static func makeBrowserApp(from candidate: BrowserCandidate, preferences: PreferencesStore) -> BrowserApp {
        if let known = KnownBrowsers.info(for: candidate.bundleIdentifier) {
            return BrowserApp(
                bundleIdentifier: candidate.bundleIdentifier,
                name: known.displayName,
                appURL: candidate.appURL,
                supportsProfiles: known.supportsProfiles,
                chromiumDataSubpath: known.chromiumDataSubpath,
                defaultProfileDirectory: preferences.defaultProfileDirectory(for: candidate.bundleIdentifier),
                isKnownBrowser: true
            )
        }
        return BrowserApp(
            bundleIdentifier: candidate.bundleIdentifier,
            name: candidate.name,
            appURL: candidate.appURL,
            supportsProfiles: false,
            chromiumDataSubpath: nil,
            defaultProfileDirectory: nil,
            isKnownBrowser: false,
            nativeSchemes: candidate.nativeSchemes
        )
    }

    private static func sortKey(for browser: BrowserApp, order: [String]) -> (Int, Int, String) {
        let orderIndex = order.firstIndex(of: browser.bundleIdentifier)
        let orderRank = orderIndex.map { $0 } ?? Int.max
        let priority = KnownBrowsers.priority(for: browser.bundleIdentifier)
        return (orderRank, priority, browser.name.lowercased())
    }

    public static func resolve(
        candidates: [BrowserCandidate],
        preferences: PreferencesStore,
        ownBundleID: String?
    ) -> BrowserDiscoveryResult {
        var byBundleID: [String: BrowserCandidate] = [:]
        for candidate in candidates {
            guard !shouldExclude(bundleIdentifier: candidate.bundleIdentifier, appURL: candidate.appURL, ownBundleID: ownBundleID) else {
                continue
            }
            if let existing = byBundleID[candidate.bundleIdentifier] {
                byBundleID[candidate.bundleIdentifier] = preferCandidate(existing, over: candidate)
            } else {
                byBundleID[candidate.bundleIdentifier] = candidate
            }
        }

        let order = preferences.browserOrder
        let hidden = preferences.hiddenBundleIDs
        let enabledExtras = preferences.enabledExtraBundleIDs

        var activeKnown: [BrowserApp] = []
        var hiddenKnown: [BrowserApp] = []
        var extraHandlers: [BrowserApp] = []

        for candidate in byBundleID.values {
            let app = makeBrowserApp(from: candidate, preferences: preferences)
            if app.isKnownBrowser {
                if hidden.contains(app.bundleIdentifier) {
                    hiddenKnown.append(app)
                } else {
                    activeKnown.append(app)
                }
            } else {
                extraHandlers.append(app)
                if !app.isNativeHandler, enabledExtras.contains(app.bundleIdentifier) {
                    activeKnown.append(app)
                }
            }
        }

        let sort: ([BrowserApp]) -> [BrowserApp] = { browsers in
            browsers.sorted {
                let lhs = sortKey(for: $0, order: order)
                let rhs = sortKey(for: $1, order: order)
                if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                return lhs.2 < rhs.2
            }
        }

        activeKnown = sort(activeKnown)
        hiddenKnown = sort(hiddenKnown)
        extraHandlers = sort(extraHandlers)
        // Append native apps only in the picker to preserve browser slots and routing.
        let nativeApps = extraHandlers.filter { $0.isNativeHandler && enabledExtras.contains($0.id) }

        return BrowserDiscoveryResult(
            activeBrowsers: activeKnown,
            hiddenBrowsers: hiddenKnown,
            extraHandlers: extraHandlers,
            pickerCandidates: activeKnown + nativeApps
        )
    }

    public static func discoverInstalled(
        preferences: PreferencesStore,
        ownBundleID: String?
    ) -> BrowserDiscoveryResult {
        let workspace = NSWorkspace.shared
        let webAppURLs = workspace.urlsForApplications(toOpen: URL(string: "https://example.com")!)
        let nativeSchemes = URLHandlerRegistry.builtIn.registeredSchemes(using: workspace.urlsForApplications(toOpen:))
        let additionalURLs = nativeSchemes.keys.filter { !webAppURLs.contains($0) }.sorted { $0.path < $1.path }
        let urls = webAppURLs + additionalURLs
        var candidates: [BrowserCandidate] = []
        for appURL in urls {
            guard let bundle = Bundle(url: appURL),
                  let bundleID = bundle.bundleIdentifier
            else { continue }
            let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.localizedInfoDictionary?["CFBundleName"] as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? appURL.deletingPathExtension().lastPathComponent
            candidates.append(BrowserCandidate(
                bundleIdentifier: bundleID,
                name: name,
                appURL: appURL,
                nativeSchemes: nativeSchemes[appURL]
            ))
        }
        return resolve(candidates: candidates, preferences: preferences, ownBundleID: ownBundleID)
    }
}
