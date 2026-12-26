import Foundation
import Testing
@testable import BregdaCore

@Suite struct RoutingDecisionEngineTests {
    private let safari = TestFixtures.safari()
    private let chrome = TestFixtures.chrome(defaultProfile: "Default")
    private var browsers: [BrowserApp] { [safari, chrome] }

    @Test func browserSourceClassifierResolvesKnownBrowsersAndWebApps() {
        #expect(BrowserSourceClassifier.hostBrowserBundleID(for: "com.apple.Safari") == "com.apple.Safari")
        #expect(BrowserSourceClassifier.hostBrowserBundleID(for: "com.google.Chrome") == "com.google.Chrome")
        #expect(BrowserSourceClassifier.hostBrowserBundleID(for: "com.apple.Safari.WebApp.1234-ABCD") == "com.apple.Safari")
        #expect(BrowserSourceClassifier.hostBrowserBundleID(for: "com.google.Chrome.app.Profile_1-pjkljhegncpn") == "com.google.Chrome")
        #expect(BrowserSourceClassifier.hostBrowserBundleID(for: "com.google.Chrome.canary.app.Default-xyz") == "com.google.Chrome.canary")
        #expect(BrowserSourceClassifier.hostBrowserBundleID(for: "com.tencent.xinWeChat") == nil)

        #expect(BrowserSourceClassifier.inferredProfileDirectory(for: "com.google.Chrome.app.Profile_2-abc") == "Profile 2")
        #expect(BrowserSourceClassifier.inferredProfileDirectory(for: "com.google.Chrome.app.Default-abc") == "Default")
        #expect(BrowserSourceClassifier.inferredProfileDirectory(for: "com.google.Chrome") == nil)
        #expect(BrowserSourceClassifier.inferredProfileDirectory(for: "com.apple.Safari.WebApp.123") == nil)
    }

    @Test func domainPatternNormalizationAndMatching() {
        #expect(DomainPatternMatcher.normalize(" https://GitHub.com/apple/swift?x=1 ") == "github.com")
        #expect(DomainPatternMatcher.normalize("*.Corp.Internal:8443/login") == "*.corp.internal")
        #expect(DomainPatternMatcher.normalize("  ") == nil)

        #expect(DomainPatternMatcher.matches(host: "github.com", pattern: "github.com") == true)
        #expect(DomainPatternMatcher.matches(host: "api.github.com", pattern: "github.com") == true)
        #expect(DomainPatternMatcher.matches(host: "notgithub.com", pattern: "github.com") == false)

        #expect(DomainPatternMatcher.matches(host: "docs.corp.internal", pattern: "*.corp.internal") == true)
        #expect(DomainPatternMatcher.matches(host: "corp.internal", pattern: "*.corp.internal") == false)
        #expect(DomainPatternMatcher.matches(host: "anything.dev", pattern: "*") == true)
    }

    @Test func externalClickFromChromeWebAppAutoReturnsWithProfile() {
        let source = LinkSourceContext(
            bundleIdentifier: "com.google.Chrome.app.Profile_1-app123",
            appName: "Linear",
            origin: .externalClick
        )
        let decision = RoutingDecisionEngine.decide(
            url: TestFixtures.sampleURL,
            source: source,
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .returnToSourceBrowser,
            rules: [],
            stripTrackingParamsByDefault: true
        )

        guard case let .autoRoute(browser, profileDir, url, reason) = decision else {
            Issue.record("Expected autoRoute")
            return
        }
        #expect(browser.bundleIdentifier == "com.google.Chrome")
        #expect(profileDir == "Profile 1")
        #expect(url.absoluteString == "https://example.com/path")
        #expect(reason == .sourceBrowserAutoReturn(sourceAppName: "Linear"))
    }

    @Test func inBrowserPreferOtherPreselectsDifferentBrowser() {
        let source = LinkSourceContext(
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            origin: .externalClick
        )
        let decision = RoutingDecisionEngine.decide(
            url: URL(string: "https://example.com")!,
            source: source,
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .preferOtherBrowser,
            rules: [],
            stripTrackingParamsByDefault: false
        )

        guard case let .showPicker(_, preselectedIndex, reason) = decision else {
            Issue.record("Expected showPicker")
            return
        }
        #expect(preselectedIndex == 1)
        #expect(reason == .sourceBrowserPreferOther)
    }

    @Test func optionModifierOverridesAutoRouteAndRules() {
        let rule = RoutingRule(
            domainPattern: "github.com",
            action: .openInBrowser(bundleID: "com.google.Chrome", profileDirectory: "Profile 1")
        )
        let source = LinkSourceContext(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome", origin: .externalClick)
        let decision = RoutingDecisionEngine.decide(
            url: URL(string: "https://github.com/apple/swift")!,
            source: source,
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .returnToSourceBrowser,
            rules: [rule],
            stripTrackingParamsByDefault: false,
            isOptionKeyHeld: true
        )

        guard case let .showPicker(_, preselectedIndex, reason) = decision else {
            Issue.record("Expected showPicker")
            return
        }
        #expect(preselectedIndex == 0)
        #expect(reason == .forcedByModifier)
    }

    @Test func rulesTakePrecedenceAndAlwaysAskCreatesException() {
        let exception = RoutingRule(
            domainPattern: "figma.com",
            action: .alwaysAsk
        )
        let workRule = RoutingRule(
            sourceAppBundleID: "com.tencent.xinWeChat",
            sourceAppName: "WeChat",
            action: .openInBrowser(bundleID: "com.google.Chrome", profileDirectory: "Profile 1")
        )

        let figmaDecision = RoutingDecisionEngine.decide(
            url: URL(string: "https://www.figma.com/file/123")!,
            source: LinkSourceContext(bundleIdentifier: "com.tencent.xinWeChat", appName: "WeChat", origin: .externalClick),
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .returnToSourceBrowser,
            rules: [exception, workRule],
            stripTrackingParamsByDefault: false
        )
        guard case let .showPicker(_, _, reason) = figmaDecision else {
            Issue.record("Expected alwaysAsk rule to show picker")
            return
        }
        #expect(reason == .matchedRule(exception))

        let otherDecision = RoutingDecisionEngine.decide(
            url: URL(string: "https://docs.example.com")!,
            source: LinkSourceContext(bundleIdentifier: "com.tencent.xinWeChat", appName: "WeChat", origin: .externalClick),
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .returnToSourceBrowser,
            rules: [exception, workRule],
            stripTrackingParamsByDefault: false
        )
        guard case let .autoRoute(browser, profileDir, _, matchedReason) = otherDecision else {
            Issue.record("Expected workRule autoRoute")
            return
        }
        #expect(browser.bundleIdentifier == "com.google.Chrome")
        #expect(profileDir == "Profile 1")
        #expect(matchedReason == .matchedRule(workRule))
    }

    @Test func disabledOrMissingTargetBrowserRuleFallsThroughSafely() {
        let missingBrowserRule = RoutingRule(
            domainPattern: "example.com",
            action: .openInBrowser(bundleID: "org.mozilla.firefox", profileDirectory: nil)
        )
        let disabledRule = RoutingRule(
            isEnabled: false,
            domainPattern: "example.com",
            action: .openInBrowser(bundleID: "com.google.Chrome", profileDirectory: nil)
        )
        let decision = RoutingDecisionEngine.decide(
            url: URL(string: "https://example.com")!,
            source: LinkSourceContext(bundleIdentifier: "com.apple.Terminal", appName: "Terminal", origin: .externalClick),
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .ask,
            rules: [disabledRule, missingBrowserRule],
            stripTrackingParamsByDefault: false
        )
        guard case let .showPicker(_, preselectedIndex, reason) = decision else {
            Issue.record("Expected fallback to picker")
            return
        }
        #expect(preselectedIndex == 0)
        #expect(reason == .defaultPicker)
    }

    @Test func activeTabHandoffPreselectsSmartDestination() {
        // From Safari (no profiles) -> preselect Chrome (index 1) so Enter immediately transfers tab.
        let fromSafari = RoutingDecisionEngine.decide(
            url: URL(string: "https://github.com/apple/swift")!,
            source: LinkSourceContext(bundleIdentifier: "com.apple.Safari", appName: "Safari", origin: .activeBrowserTab),
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .returnToSourceBrowser,
            rules: [
                RoutingRule(domainPattern: "github.com", action: .openInBrowser(bundleID: "com.apple.Safari", profileDirectory: nil)),
            ],
            stripTrackingParamsByDefault: false
        )
        guard case let .showPicker(_, safariNextIdx, safariReason) = fromSafari else {
            Issue.record("Active tab handoff should always show picker")
            return
        }
        #expect(safariNextIdx == 1)
        #expect(safariReason == .activeTabHandoff)

        // From Chrome (supports profiles) -> keep Chrome highlighted (index 1) so → opens profiles while ⌘1 jumps to Safari.
        let fromChrome = RoutingDecisionEngine.decide(
            url: URL(string: "https://github.com/apple/swift")!,
            source: LinkSourceContext(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome", origin: .activeBrowserTab),
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .returnToSourceBrowser,
            rules: [],
            stripTrackingParamsByDefault: false
        )
        guard case let .showPicker(_, chromeNextIdx, _) = fromChrome else {
            Issue.record("Active tab handoff from Chrome should show picker")
            return
        }
        #expect(chromeNextIdx == 1)
    }

    @Test func showPickerPreservesOriginalURLForInteractiveTrackerToggle() {
        let decision = RoutingDecisionEngine.decide(
            url: TestFixtures.sampleURL,
            source: LinkSourceContext(bundleIdentifier: "com.apple.Terminal", appName: "Terminal", origin: .externalClick),
            activeBrowsers: browsers,
            inBrowserLinkBehavior: .ask,
            rules: [],
            stripTrackingParamsByDefault: true
        )
        guard case let .showPicker(shownURL, _, _) = decision else {
            Issue.record("Expected showPicker")
            return
        }
        #expect(shownURL == TestFixtures.sampleURL)
    }
}
