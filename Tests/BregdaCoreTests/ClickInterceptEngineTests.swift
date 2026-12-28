import Foundation
import Testing
@testable import BregdaCore

@Suite struct ClickInterceptEngineTests {
    private let safari = TestFixtures.safari()
    private let chrome = TestFixtures.chrome(defaultProfile: "Default")
    private var browsers: [BrowserApp] { [safari, chrome] }

    private var enabledPrefs: ClickInterceptPreferences {
        ClickInterceptPreferences(isEnabled: true)
    }

    @Test func disabledPreferencesNeverInspectOrIntercept() {
        let prefs = ClickInterceptPreferences(isEnabled: false)
        #expect(
            ClickInterceptEngine.shouldInspectClick(
                sourceBundleID: "com.tencent.xinWeChat",
                modifiers: [],
                preferences: prefs,
                rules: []
            ) == false
        )
        let decision = ClickInterceptEngine.decide(
            clickedURL: URL(string: "https://example.com")!,
            pageURL: nil,
            source: LinkSourceContext(bundleIdentifier: "com.tencent.xinWeChat", appName: "WeChat"),
            modifiers: [.option],
            preferences: prefs,
            activeBrowsers: browsers,
            rules: [],
            stripTrackingParamsByDefault: false
        )
        #expect(decision == .passThrough)
    }

    @Test func preFilterSkipsIrrelevantAppsAndNonMatchingBrowsers() {
        // Normal Finder / Terminal click without modifier -> no AX call
        #expect(
            ClickInterceptEngine.shouldInspectClick(
                sourceBundleID: "com.apple.Terminal",
                modifiers: [],
                preferences: enabledPrefs,
                rules: []
            ) == false
        )

        // Chrome without rules and without cross-site enabled -> no AX call on plain click
        #expect(
            ClickInterceptEngine.shouldInspectClick(
                sourceBundleID: "com.google.Chrome",
                modifiers: [],
                preferences: enabledPrefs,
                rules: []
            ) == false
        )

        // Chrome WITH Option modifier -> inspect!
        #expect(
            ClickInterceptEngine.shouldInspectClick(
                sourceBundleID: "com.google.Chrome",
                modifiers: [.option],
                preferences: enabledPrefs,
                rules: []
            ) == true
        )

        // WeChat AND its WeChatAppEx helper -> always inspect on plain click!
        #expect(
            ClickInterceptEngine.shouldInspectClick(
                sourceBundleID: "com.tencent.xinWeChat",
                modifiers: [],
                preferences: enabledPrefs,
                rules: []
            ) == true
        )
        #expect(
            ClickInterceptEngine.shouldInspectClick(
                sourceBundleID: "com.tencent.flue.WeChatAppEx",
                modifiers: [],
                preferences: enabledPrefs,
                rules: []
            ) == true
        )

        // Never inspect Bregda itself
        #expect(
            ClickInterceptEngine.shouldInspectClick(
                sourceBundleID: KnownBrowsers.bregdaOwnBundleID,
                modifiers: [.option],
                preferences: enabledPrefs,
                rules: []
            ) == false
        )
    }

    @Test func modifierClickInChromeInterceptsToPicker() {
        let url = URL(string: "https://github.com/apple/swift")!
        let decision = ClickInterceptEngine.decide(
            clickedURL: url,
            pageURL: URL(string: "https://github.com")!,
            source: LinkSourceContext(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome"),
            modifiers: [.option],
            preferences: enabledPrefs,
            activeBrowsers: browsers,
            rules: [],
            stripTrackingParamsByDefault: false
        )
        #expect(decision == .interceptToPicker(url: url, reason: .modifierClick))
    }

    @Test func directClickInWeChatInterceptsToPickerOrMatchingRule() {
        let url = URL(string: "https://github.com/apple/swift?utm_source=wechat")!
        let wechat = LinkSourceContext(bundleIdentifier: "com.tencent.xinWeChat", appName: "WeChat")

        // Without rule -> Picker (preserving original URL for interactive tracker toggle)
        let pickerDecision = ClickInterceptEngine.decide(
            clickedURL: url,
            pageURL: nil,
            source: wechat,
            modifiers: [],
            preferences: enabledPrefs,
            activeBrowsers: browsers,
            rules: [],
            stripTrackingParamsByDefault: true
        )
        #expect(pickerDecision == .interceptToPicker(url: url, reason: .alwaysInterceptApp))

        // With rule -> Auto-route cleanly (stripping trackers)
        let rule = RoutingRule(
            sourceAppBundleID: "com.tencent.xinWeChat",
            sourceAppName: "WeChat",
            action: .openInBrowser(bundleID: "com.google.Chrome", profileDirectory: "Profile 1")
        )
        let ruleDecision = ClickInterceptEngine.decide(
            clickedURL: url,
            pageURL: nil,
            source: wechat,
            modifiers: [],
            preferences: enabledPrefs,
            activeBrowsers: browsers,
            rules: [rule],
            stripTrackingParamsByDefault: true
        )
        guard case let .interceptToAutoRoute(browser, profileDir, routedURL, reason) = ruleDecision else {
            Issue.record("Expected auto-route for WeChat rule")
            return
        }
        #expect(browser.bundleIdentifier == "com.google.Chrome")
        #expect(profileDir == "Profile 1")
        #expect(routedURL.absoluteString == "https://github.com/apple/swift")
        #expect(reason == .alwaysInterceptApp)
    }

    @Test func browserRuleInterceptsOnlyWhenTargetingAnotherBrowserOrExplicitProfile() {
        let chromeSource = LinkSourceContext(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome")
        let safariRule = RoutingRule(
            domainPattern: "apple.com",
            action: .openInBrowser(bundleID: "com.apple.Safari", profileDirectory: nil)
        )
        let sameChromeNoProfileRule = RoutingRule(
            domainPattern: "google.com",
            action: .openInBrowser(bundleID: "com.google.Chrome", profileDirectory: nil)
        )
        let chromeWorkProfileRule = RoutingRule(
            domainPattern: "corp.dev",
            action: .openInBrowser(bundleID: "com.google.Chrome", profileDirectory: "Profile 1")
        )

        // Chrome -> apple.com (Safari rule) => intercept & auto-route to Safari
        let toSafari = ClickInterceptEngine.decide(
            clickedURL: URL(string: "https://developer.apple.com/documentation")!,
            pageURL: URL(string: "https://github.com")!,
            source: chromeSource,
            modifiers: [],
            preferences: enabledPrefs,
            activeBrowsers: browsers,
            rules: [safariRule, sameChromeNoProfileRule, chromeWorkProfileRule],
            stripTrackingParamsByDefault: false
        )
        guard case let .interceptToAutoRoute(targetBrowser, _, _, _) = toSafari else {
            Issue.record("Expected cross-browser rule intercept")
            return
        }
        #expect(targetBrowser.bundleIdentifier == "com.apple.Safari")

        // Chrome -> google.com (same browser, no explicit profile) => passThrough!
        let sameBrowser = ClickInterceptEngine.decide(
            clickedURL: URL(string: "https://www.google.com/search?q=swift")!,
            pageURL: URL(string: "https://github.com")!,
            source: chromeSource,
            modifiers: [],
            preferences: enabledPrefs,
            activeBrowsers: browsers,
            rules: [safariRule, sameChromeNoProfileRule, chromeWorkProfileRule],
            stripTrackingParamsByDefault: false
        )
        #expect(sameBrowser == .passThrough)

        // Chrome -> corp.dev (explicit Profile 1 rule) => intercept to route into Profile 1!
        let profileSwitch = ClickInterceptEngine.decide(
            clickedURL: URL(string: "https://app.corp.dev/home")!,
            pageURL: URL(string: "https://github.com")!,
            source: chromeSource,
            modifiers: [],
            preferences: enabledPrefs,
            activeBrowsers: browsers,
            rules: [safariRule, sameChromeNoProfileRule, chromeWorkProfileRule],
            stripTrackingParamsByDefault: false
        )
        guard case let .interceptToAutoRoute(profileBrowser, profileDir, _, _) = profileSwitch else {
            Issue.record("Expected explicit profile rule intercept")
            return
        }
        #expect(profileBrowser.bundleIdentifier == "com.google.Chrome")
        #expect(profileDir == "Profile 1")
    }

    @Test func browserCrossSiteInterceptPassesSameSiteAndInterceptsExternalSite() {
        var prefs = enabledPrefs
        prefs.interceptBrowserCrossSiteLinks = true
        let chromeSource = LinkSourceContext(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome")

        // Same registrable site (gist.github.com on github.com) -> pass through
        let sameSite = ClickInterceptEngine.decide(
            clickedURL: URL(string: "https://gist.github.com/user/123")!,
            pageURL: URL(string: "https://github.com/apple/swift")!,
            source: chromeSource,
            modifiers: [],
            preferences: prefs,
            activeBrowsers: browsers,
            rules: [],
            stripTrackingParamsByDefault: false
        )
        #expect(sameSite == .passThrough)

        // Different site (docs.stripe.com on github.com) -> intercept to Picker!
        let external = URL(string: "https://docs.stripe.com/api")!
        let crossSite = ClickInterceptEngine.decide(
            clickedURL: external,
            pageURL: URL(string: "https://github.com/apple/swift")!,
            source: chromeSource,
            modifiers: [],
            preferences: prefs,
            activeBrowsers: browsers,
            rules: [],
            stripTrackingParamsByDefault: false
        )
        #expect(crossSite == .interceptToPicker(url: external, reason: .crossSiteBrowserLink))
    }

    @Test func windowHandoffRespectsWeChatAppExHelperAndToggle() {
        let articleURL = URL(string: "https://mp.weixin.qq.com/s/abcdef123")!
        let helperSource = LinkSourceContext(bundleIdentifier: "com.tencent.flue.WeChatAppEx", appName: "WeChat")

        let handoff = ClickInterceptEngine.decideWindowHandoff(
            webAreaURL: articleURL,
            source: helperSource,
            preferences: enabledPrefs,
            activeBrowsers: browsers,
            rules: [],
            stripTrackingParamsByDefault: false
        )
        #expect(handoff == .interceptToPicker(url: articleURL, reason: .inAppBrowserWindowHandoff))

        var disabledHandoffPrefs = enabledPrefs
        disabledHandoffPrefs.handoffInAppBrowserWindows = false
        #expect(
            ClickInterceptEngine.decideWindowHandoff(
                webAreaURL: articleURL,
                source: helperSource,
                preferences: disabledHandoffPrefs,
                activeBrowsers: browsers,
                rules: [],
                stripTrackingParamsByDefault: false
            ) == .passThrough
        )
    }

    @Test func urlTextHitDetectorAndHostAffinity() {
        let chatMessage = "Check this repo https://github.com/SheathedSharp/bregda and docs https://swift.org/docs"
        let firstURL = URLTextHitDetector.extractURL(in: chatMessage, nearCharacterIndex: 25)
        #expect(firstURL?.host == "github.com")

        let secondURL = URLTextHitDetector.extractURL(in: chatMessage, nearCharacterIndex: 70)
        #expect(secondURL?.host == "swift.org")

        // Clicking plain prose far from URLs -> nil!
        #expect(URLTextHitDetector.extractURL(in: chatMessage, nearCharacterIndex: 3) == nil)

        // Paragraph without cursor index -> nil (avoids false positives on normal chat clicks)
        #expect(URLTextHitDetector.extractURL(in: chatMessage, nearCharacterIndex: nil) == nil)

        // Single URL bubble without cursor index -> matched!
        #expect(URLTextHitDetector.extractURL(in: "  https://example.com/a/b  ", nearCharacterIndex: nil)?.host == "example.com")

        // HostAffinity handles compound suffixes
        #expect(HostAffinity.isSameSite(URL(string: "https://sub.example.com.cn/a")!, URL(string: "https://example.com.cn/b")!) == true)
        #expect(HostAffinity.isSameSite(URL(string: "https://foo.com.cn")!, URL(string: "https://bar.com.cn")!) == false)
    }
}
