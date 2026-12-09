import Foundation

public struct KnownBrowserInfo: Sendable, Hashable {
    public let bundleIdentifier: String
    public let displayName: String
    public let priority: Int
    public let chromiumDataSubpath: String?

    public var supportsProfiles: Bool { chromiumDataSubpath != nil }
}

public enum KnownBrowsers {
    public static let bregdaOwnBundleID = "io.github.sheathedsharp.bregda"

    public static let hardExcludedBundleIDs: Set<String> = [
        bregdaOwnBundleID,
        "com.sindresorhus.Velja",
        "com.choosyosx.Choosy",
        "com.browserosaurus",
        "net.kassett.finicky",
        "com.johnste.finicky",
        "app.loshadki.OpenIn",
        "co.bumbleshoot.Bumpr",
        "com.browsr.Browsr",
    ]

    public static let all: [KnownBrowserInfo] = [
        KnownBrowserInfo(bundleIdentifier: "com.apple.Safari", displayName: "Safari", priority: 1, chromiumDataSubpath: nil),
        KnownBrowserInfo(bundleIdentifier: "com.google.Chrome", displayName: "Google Chrome", priority: 2, chromiumDataSubpath: "Google/Chrome"),
        KnownBrowserInfo(bundleIdentifier: "com.google.Chrome.canary", displayName: "Chrome Canary", priority: 3, chromiumDataSubpath: "Google/Chrome Canary"),
        KnownBrowserInfo(bundleIdentifier: "com.google.Chrome.beta", displayName: "Chrome Beta", priority: 4, chromiumDataSubpath: "Google/Chrome Beta"),
        KnownBrowserInfo(bundleIdentifier: "company.thebrowser.Browser", displayName: "Arc", priority: 5, chromiumDataSubpath: "Arc/User Data"),
        KnownBrowserInfo(bundleIdentifier: "com.brave.Browser", displayName: "Brave Browser", priority: 6, chromiumDataSubpath: "BraveSoftware/Brave-Browser"),
        KnownBrowserInfo(bundleIdentifier: "com.microsoft.edgemac", displayName: "Microsoft Edge", priority: 7, chromiumDataSubpath: "Microsoft Edge"),
        KnownBrowserInfo(bundleIdentifier: "com.vivaldi.Vivaldi", displayName: "Vivaldi", priority: 8, chromiumDataSubpath: "Vivaldi"),
        KnownBrowserInfo(bundleIdentifier: "org.mozilla.firefox", displayName: "Firefox", priority: 9, chromiumDataSubpath: nil),
        KnownBrowserInfo(bundleIdentifier: "app.zen-browser.zen", displayName: "Zen Browser", priority: 10, chromiumDataSubpath: nil),
        KnownBrowserInfo(bundleIdentifier: "com.kagi.kagimacOS", displayName: "Orion", priority: 11, chromiumDataSubpath: nil),
        KnownBrowserInfo(bundleIdentifier: "com.operasoftware.Opera", displayName: "Opera", priority: 12, chromiumDataSubpath: "com.operasoftware.Opera"),
        KnownBrowserInfo(bundleIdentifier: "org.chromium.Chromium", displayName: "Chromium", priority: 13, chromiumDataSubpath: "Chromium"),
        KnownBrowserInfo(bundleIdentifier: "company.thebrowser.dia", displayName: "Dia", priority: 14, chromiumDataSubpath: "Dia/User Data"),
    ]

    public static func info(for bundleID: String) -> KnownBrowserInfo? {
        all.first { $0.bundleIdentifier == bundleID }
    }

    public static func priority(for bundleID: String) -> Int {
        info(for: bundleID)?.priority ?? Int.max
    }
}