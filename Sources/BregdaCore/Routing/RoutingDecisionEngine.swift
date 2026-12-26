import Foundation

public enum RoutingReason: Equatable, Sendable {
    case matchedRule(RoutingRule)
    case sourceBrowserAutoReturn(sourceAppName: String?)
    case sourceBrowserPreferOther
    case activeTabHandoff
    case forcedByModifier
    case forcedByScheme
    case defaultPicker
}

public enum RoutingDecision: Equatable, Sendable {
    case autoRoute(browser: BrowserApp, profileDirectory: String?, url: URL, reason: RoutingReason)
    case showPicker(url: URL, preselectedBrowserIndex: Int, reason: RoutingReason)
}

public enum RoutingDecisionEngine {
    public static func decide(
        url: URL,
        source: LinkSourceContext,
        activeBrowsers: [BrowserApp],
        inBrowserLinkBehavior: InBrowserLinkBehavior,
        rules: [RoutingRule],
        stripTrackingParamsByDefault: Bool,
        isOptionKeyHeld: Bool = false,
        forceShowPicker: Bool = false
    ) -> RoutingDecision {
        let resolvedURL = stripTrackingParamsByDefault
            ? URLDisplayFormatter.format(url).cleanedURL
            : url

        if isOptionKeyHeld {
            return .showPicker(
                url: resolvedURL,
                preselectedBrowserIndex: 0,
                reason: .forcedByModifier
            )
        }

        if forceShowPicker {
            let index = smartHandoffPreselectionIndex(source: source, activeBrowsers: activeBrowsers)
            let reason: RoutingReason = source.origin == .bregdaScheme ? .forcedByScheme : .activeTabHandoff
            return .showPicker(
                url: resolvedURL,
                preselectedBrowserIndex: index,
                reason: reason
            )
        }

        switch source.origin {
        case .activeBrowserTab:
            let index = smartHandoffPreselectionIndex(source: source, activeBrowsers: activeBrowsers)
            return .showPicker(
                url: resolvedURL,
                preselectedBrowserIndex: index,
                reason: .activeTabHandoff
            )

        case .clipboard, .manual:
            return .showPicker(
                url: resolvedURL,
                preselectedBrowserIndex: 0,
                reason: .defaultPicker
            )

        case .externalClick, .bregdaScheme:
            break
        }

        // 1. Evaluate explicit user rules in priority order.
        for rule in rules where rule.matches(url: resolvedURL, source: source) {
            switch rule.action {
            case .alwaysAsk:
                return .showPicker(
                    url: resolvedURL,
                    preselectedBrowserIndex: 0,
                    reason: .matchedRule(rule)
                )

            case let .openInBrowser(bundleID, profileDirectory):
                if let browser = activeBrowsers.first(where: { $0.bundleIdentifier == bundleID }) {
                    return .autoRoute(
                        browser: browser,
                        profileDirectory: profileDirectory,
                        url: resolvedURL,
                        reason: .matchedRule(rule)
                    )
                }

            case .returnToSourceBrowser:
                if let hostID = source.inferredHostBrowserBundleID,
                   let browser = activeBrowsers.first(where: { $0.bundleIdentifier == hostID })
                {
                    return .autoRoute(
                        browser: browser,
                        profileDirectory: source.inferredProfileDirectory,
                        url: resolvedURL,
                        reason: .matchedRule(rule)
                    )
                }
            }
        }

        // 2. Apply built-in in-browser / Web App link behavior for external clicks.
        if source.origin == .externalClick,
           let hostID = source.inferredHostBrowserBundleID,
           let sourceBrowser = activeBrowsers.first(where: { $0.bundleIdentifier == hostID })
        {
            switch inBrowserLinkBehavior {
            case .returnToSourceBrowser:
                return .autoRoute(
                    browser: sourceBrowser,
                    profileDirectory: source.inferredProfileDirectory,
                    url: resolvedURL,
                    reason: .sourceBrowserAutoReturn(sourceAppName: source.appName ?? sourceBrowser.name)
                )

            case .preferOtherBrowser:
                let otherIndex = firstOtherBrowserIndex(excluding: hostID, in: activeBrowsers)
                return .showPicker(
                    url: resolvedURL,
                    preselectedBrowserIndex: otherIndex,
                    reason: .sourceBrowserPreferOther
                )

            case .ask:
                return .showPicker(
                    url: resolvedURL,
                    preselectedBrowserIndex: 0,
                    reason: .defaultPicker
                )
            }
        }

        return .showPicker(
            url: resolvedURL,
            preselectedBrowserIndex: 0,
            reason: .defaultPicker
        )
    }

    private static func firstOtherBrowserIndex(excluding bundleID: String, in browsers: [BrowserApp]) -> Int {
        browsers.firstIndex(where: { $0.bundleIdentifier != bundleID }) ?? 0
    }

    /// When grabbing an active tab from a non-profile browser (e.g. Safari), preselect another browser
    /// so Enter immediately hands off across browsers. For profile-capable browsers (e.g. Chrome),
    /// highlight that browser so `→` or `Tab` drills straight into its profiles while `⌘1` jumps elsewhere.
    private static func smartHandoffPreselectionIndex(
        source: LinkSourceContext,
        activeBrowsers: [BrowserApp]
    ) -> Int {
        guard let hostID = source.inferredHostBrowserBundleID,
              let sourceIndex = activeBrowsers.firstIndex(where: { $0.bundleIdentifier == hostID })
        else {
            return 0
        }

        if activeBrowsers[sourceIndex].supportsProfiles {
            return sourceIndex
        }
        return firstOtherBrowserIndex(excluding: hostID, in: activeBrowsers)
    }
}
