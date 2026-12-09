import Foundation
import Testing
@testable import BregdaCore

@Suite struct BrowserDiscoveryTests {
    @Test func excludesSelfVeljaAndPlaywrightChrome() {
        let prefs = PreferencesStore(userDefaults: UserDefaults(suiteName: UUID().uuidString)!)
        let candidates = [
            BrowserCandidate(bundleIdentifier: "io.github.sheathedsharp.bregda", name: "Bregda", appURL: TestFixtures.appURL("Bregda")),
            BrowserCandidate(bundleIdentifier: "com.sindresorhus.Velja", name: "Velja", appURL: TestFixtures.appURL("Velja")),
            BrowserCandidate(
                bundleIdentifier: "com.google.Chrome.for.testing",
                name: "Google Chrome for Testing",
                appURL: URL(fileURLWithPath: "/Users/me/ms-playwright/chrome/Google Chrome for Testing.app")
            ),
            BrowserCandidate(
                bundleIdentifier: "com.apple.Safari",
                name: "Safari",
                appURL: TestFixtures.safariCryptexURL()
            ),
            BrowserCandidate(
                bundleIdentifier: "com.google.Chrome",
                name: "Google Chrome",
                appURL: TestFixtures.appURL("Google Chrome")
            ),
        ]

        let result = BrowserDiscovery.resolve(candidates: candidates, preferences: prefs, ownBundleID: "com.custom.own")

        #expect(result.activeBrowsers.count == 2)
        #expect(result.activeBrowsers[0].bundleIdentifier == "com.apple.Safari")
        #expect(result.activeBrowsers[1].bundleIdentifier == "com.google.Chrome")
        #expect(result.extraHandlers.isEmpty)
    }

    @Test func hidesT3CodeInExtraHandlersUnlessEnabled() {
        let suite = UserDefaults(suiteName: UUID().uuidString)!
        let prefs = PreferencesStore(userDefaults: suite)

        let candidates = [
            BrowserCandidate(
                bundleIdentifier: "com.apple.Safari",
                name: "Safari",
                appURL: TestFixtures.safariCryptexURL()
            ),
            BrowserCandidate(
                bundleIdentifier: "com.google.Chrome",
                name: "Chrome",
                appURL: TestFixtures.appURL("Google Chrome")
            ),
            BrowserCandidate(
                bundleIdentifier: "com.example.t3code",
                name: "T3 Code",
                appURL: TestFixtures.appURL("T3 Code")
            ),
        ]

        let without = BrowserDiscovery.resolve(candidates: candidates, preferences: prefs, ownBundleID: nil)
        #expect(without.activeBrowsers.count == 2)
        #expect(without.extraHandlers.count == 1)
        #expect(without.extraHandlers[0].bundleIdentifier == "com.example.t3code")

        prefs.enabledExtraBundleIDs = ["com.example.t3code"]
        let withEnabled = BrowserDiscovery.resolve(candidates: candidates, preferences: prefs, ownBundleID: nil)
        #expect(withEnabled.activeBrowsers.count == 3)
        #expect(withEnabled.extraHandlers.count == 1)
    }

    @Test func respectsCustomOrderHiddenAndSafariCryptexPath() {
        let suite = UserDefaults(suiteName: UUID().uuidString)!
        let prefs = PreferencesStore(userDefaults: suite)
        prefs.browserOrder = ["com.google.Chrome", "com.apple.Safari"]
        prefs.hiddenBundleIDs = ["com.brave.Browser"]

        let candidates = [
            BrowserCandidate(bundleIdentifier: "com.apple.Safari", name: "Safari", appURL: TestFixtures.safariCryptexURL()),
            BrowserCandidate(bundleIdentifier: "com.google.Chrome", name: "Chrome", appURL: TestFixtures.appURL("Google Chrome")),
            BrowserCandidate(bundleIdentifier: "com.brave.Browser", name: "Brave", appURL: TestFixtures.appURL("Brave Browser")),
        ]

        let result = BrowserDiscovery.resolve(candidates: candidates, preferences: prefs, ownBundleID: nil)

        #expect(result.activeBrowsers.map(\.bundleIdentifier) == ["com.google.Chrome", "com.apple.Safari"])
        #expect(result.hiddenBrowsers.count == 1)
        #expect(result.hiddenBrowsers[0].bundleIdentifier == "com.brave.Browser")
        #expect(result.activeBrowsers[1].appURL.path.contains("Cryptexes"))
    }

    @Test func prefersApplicationsOverOtherPathsForDuplicateBundleID() {
        let prefs = PreferencesStore(userDefaults: UserDefaults(suiteName: UUID().uuidString)!)
        let candidates = [
            BrowserCandidate(
                bundleIdentifier: "com.google.Chrome",
                name: "Chrome Downloads",
                appURL: URL(fileURLWithPath: "/Users/me/Downloads/Google Chrome.app")
            ),
            BrowserCandidate(
                bundleIdentifier: "com.google.Chrome",
                name: "Chrome",
                appURL: TestFixtures.appURL("Google Chrome")
            ),
        ]

        let result = BrowserDiscovery.resolve(candidates: candidates, preferences: prefs, ownBundleID: nil)
        #expect(result.activeBrowsers.count == 1)
        #expect(result.activeBrowsers[0].appURL.path == "/Applications/Google Chrome.app")
    }
}