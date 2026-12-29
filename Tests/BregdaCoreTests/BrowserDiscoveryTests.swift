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
        #expect(withEnabled.pickerCandidates == withEnabled.activeBrowsers)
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

    @Test(arguments: ["zoommtg", "zoomus"])
    func nativeAppRequiresInstallationAndOptInAndIsOnlyAvailableToThePicker(scheme: String) {
        let prefs = PreferencesStore(userDefaults: UserDefaults(suiteName: UUID().uuidString)!)
        let zoom = TestFixtures.zoom(schemes: [scheme])
        let candidate = BrowserCandidate(
            bundleIdentifier: zoom.id, name: zoom.name, appURL: zoom.appURL, nativeSchemes: zoom.nativeSchemes
        )
        let safari = TestFixtures.safari()
        let safariCandidate = BrowserCandidate(
            bundleIdentifier: safari.id, name: safari.name, appURL: safari.appURL, nativeSchemes: [scheme]
        )

        let disabled = BrowserDiscovery.resolve(candidates: [safariCandidate, candidate], preferences: prefs, ownBundleID: nil)
        #expect(disabled.extraHandlers == [zoom])
        #expect(disabled.pickerCandidates == [safari])

        prefs.enabledExtraBundleIDs = [zoom.id]
        let absent = BrowserDiscovery.resolve(candidates: [], preferences: prefs, ownBundleID: nil)
        #expect(absent.extraHandlers.isEmpty)
        #expect(absent.pickerCandidates.isEmpty)

        let enabled = BrowserDiscovery.resolve(
            candidates: [safariCandidate, candidate, candidate], preferences: prefs, ownBundleID: nil
        )
        #expect(enabled.extraHandlers == [zoom])
        #expect(enabled.activeBrowsers == [safari])
        #expect(enabled.pickerCandidates == [safari, zoom])
    }

    @Test func discoveryKeepsAllRegisteredSchemesPerApp() {
        let supportsBoth = TestFixtures.appURL("Both Schemes")
        let zoomusOnly = TestFixtures.appURL("Zoomus Only")
        let zoommtgOnly = TestFixtures.appURL("Zoommtg Only")
        let registeredApps = [
            "zoommtg": [supportsBoth, zoommtgOnly],
            "zoomus": [supportsBoth, zoomusOnly],
        ]

        let handlers = URLHandlerRegistry.builtIn.registeredSchemes { url in
            registeredApps[url.scheme ?? ""] ?? []
        }

        #expect(handlers == [
            supportsBoth: ["zoommtg", "zoomus"],
            zoomusOnly: ["zoomus"],
            zoommtgOnly: ["zoommtg"],
        ])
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
