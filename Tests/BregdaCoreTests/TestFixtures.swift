import Foundation
@testable import BregdaCore

enum TestFixtures {
    static func appURL(_ name: String) -> URL {
        URL(fileURLWithPath: "/Applications/\(name).app")
    }

    static func safariCryptexURL() -> URL {
        URL(fileURLWithPath: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app")
    }

    static func safari() -> BrowserApp {
        BrowserApp(
            bundleIdentifier: "com.apple.Safari",
            name: "Safari",
            appURL: safariCryptexURL(),
            supportsProfiles: false,
            chromiumDataSubpath: nil
        )
    }

    static func chrome(defaultProfile: String? = nil) -> BrowserApp {
        BrowserApp(
            bundleIdentifier: "com.google.Chrome",
            name: "Google Chrome",
            appURL: appURL("Google Chrome"),
            supportsProfiles: true,
            chromiumDataSubpath: "Google/Chrome",
            defaultProfileDirectory: defaultProfile
        )
    }

    static func t3Code() -> BrowserApp {
        BrowserApp(
            bundleIdentifier: "com.example.t3code",
            name: "T3 Code",
            appURL: appURL("T3 Code"),
            supportsProfiles: false,
            chromiumDataSubpath: nil,
            isKnownBrowser: false
        )
    }

    static func zoom(schemes: Set<String> = ["zoommtg"]) -> BrowserApp {
        BrowserApp(
            bundleIdentifier: "com.example.meeting-client",
            name: "Example Meeting Client",
            appURL: appURL("Example Meeting Client"),
            supportsProfiles: false,
            chromiumDataSubpath: nil,
            isKnownBrowser: false,
            nativeSchemes: schemes
        )
    }

    static let sampleURL = URL(string: "https://example.com/path?utm_source=x&fbclid=abc")!
}
