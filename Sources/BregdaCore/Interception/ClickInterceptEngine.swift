import Foundation

public enum InterceptReason: Equatable, Sendable {
    case modifierClick
    case alwaysInterceptApp
    case matchedBrowserRule(RoutingRule)
    case crossSiteBrowserLink
    case inAppBrowserWindowHandoff
}

public enum ClickInterceptDecision: Equatable, Sendable {
    case passThrough
    case interceptToPicker(url: URL, reason: InterceptReason)
    case interceptToAutoRoute(
        browser: BrowserApp,
        profileDirectory: String?,
        url: URL,
        reason: InterceptReason
    )
}

public enum ClickInterceptEngine {
    private static let allowedSchemes: Set<String> = ["http", "https"]

    /// Fast pre-filter executed inside the global `CGEventTap` BEFORE making any Accessibility IPC call.
    /// Guarantees zero AX overhead on clicks that cannot possibly be intercepted.
    public static func shouldInspectClick(
        sourceBundleID: String?,
        modifiers: ShortcutModifiers,
        preferences: ClickInterceptPreferences,
        rules: [RoutingRule],
        ownBundleID: String? = KnownBrowsers.bregdaOwnBundleID
    ) -> Bool {
        guard preferences.isEnabled else { return false }

        if let sourceBundleID {
            if sourceBundleID == KnownBrowsers.bregdaOwnBundleID { return false }
            if let ownBundleID, sourceBundleID == ownBundleID { return false }
        }

        // 1. Modifier + Click works in any external app (Chrome, Safari, WeChat, etc.)
        if preferences.modifierTrigger.matches(modifiers: modifiers) {
            return true
        }

        // Direct clicks require no modifier keys pressed (avoid interfering with ⌘-click new tab, ⇧-click select, etc.)
        guard modifiers.isEmpty else { return false }

        guard let sourceBundleID, !sourceBundleID.isEmpty else { return false }

        // 2. Always-intercept apps (WeChat, WeCom, QQ, custom apps)
        let canonical = KnownInAppBrowserApps.canonicalBundleID(for: sourceBundleID)
        if preferences.alwaysInterceptBundleIDs.contains(canonical)
            || preferences.alwaysInterceptBundleIDs.contains(sourceBundleID)
        {
            return true
        }

        // 3. Known browsers (Chrome, Safari, Arc...) when rule-matching or cross-site intercept is enabled
        if BrowserSourceClassifier.hostBrowserBundleID(for: sourceBundleID) != nil {
            if preferences.interceptBrowserCrossSiteLinks {
                return true
            }
            if preferences.interceptBrowserRuleMatches && rules.contains(where: { $0.isEnabled && $0.hasMatcher }) {
                return true
            }
        }

        return false
    }

    public static func decide(
        clickedURL: URL,
        pageURL: URL?,
        source: LinkSourceContext,
        modifiers: ShortcutModifiers,
        preferences: ClickInterceptPreferences,
        activeBrowsers: [BrowserApp],
        rules: [RoutingRule],
        stripTrackingParamsByDefault: Bool
    ) -> ClickInterceptDecision {
        guard preferences.isEnabled else { return .passThrough }
        guard let scheme = clickedURL.scheme?.lowercased(),
              allowedSchemes.contains(scheme),
              let host = clickedURL.host,
              !host.isEmpty
        else { return .passThrough }

        let cleanedURL = stripTrackingParamsByDefault
            ? URLDisplayFormatter.format(clickedURL).cleanedURL
            : clickedURL

        // 1. Explicit Modifier + Click always opens Bregda Picker for deliberate browser/profile choice.
        if preferences.modifierTrigger.matches(modifiers: modifiers) {
            return .interceptToPicker(url: clickedURL, reason: .modifierClick)
        }

        guard modifiers.isEmpty else { return .passThrough }

        // 2. Always-intercept apps (WeChat, WeCom, QQ, custom in-app-browser apps).
        if let sourceID = source.bundleIdentifier {
            let canonical = KnownInAppBrowserApps.canonicalBundleID(for: sourceID)
            if preferences.alwaysInterceptBundleIDs.contains(canonical)
                || preferences.alwaysInterceptBundleIDs.contains(sourceID)
            {
                let normalizedSource = LinkSourceContext(
                    bundleIdentifier: canonical,
                    appName: source.appName,
                    origin: .externalClick
                )
                return resolveViaRulesOrPicker(
                    originalURL: clickedURL,
                    cleanedURL: cleanedURL,
                    source: normalizedSource,
                    activeBrowsers: activeBrowsers,
                    rules: rules,
                    fallbackReason: .alwaysInterceptApp
                )
            }
        }

        // 3. Direct clicks inside web browsers (Chrome, Safari, Arc, Brave, Edge...)
        if let hostBrowserID = source.inferredHostBrowserBundleID {
            if preferences.interceptBrowserRuleMatches {
                for rule in rules where rule.matches(url: clickedURL, source: source) {
                    switch rule.action {
                    case .alwaysAsk:
                        return .interceptToPicker(url: clickedURL, reason: .matchedBrowserRule(rule))

                    case let .openInBrowser(targetBundleID, targetProfileDir):
                        // Only intercept if the rule sends the link to a DIFFERENT browser or an explicit profile.
                        let isDifferentBrowser = targetBundleID != hostBrowserID
                        let hasExplicitProfile = targetProfileDir.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
                        guard isDifferentBrowser || hasExplicitProfile else {
                            return .passThrough
                        }
                        if let browser = activeBrowsers.first(where: { $0.bundleIdentifier == targetBundleID }) {
                            return .interceptToAutoRoute(
                                browser: browser,
                                profileDirectory: targetProfileDir,
                                url: cleanedURL,
                                reason: .matchedBrowserRule(rule)
                            )
                        }

                    case .returnToSourceBrowser:
                        return .passThrough
                    }
                }
            }

            if preferences.interceptBrowserCrossSiteLinks,
               let pageURL,
               !HostAffinity.isSameSite(clickedURL, pageURL)
            {
                return .interceptToPicker(url: clickedURL, reason: .crossSiteBrowserLink)
            }
        }

        return .passThrough
    }

    /// Evaluates a URL discovered from a newly opened in-app built-in browser window (e.g. WeChat link card).
    public static func decideWindowHandoff(
        webAreaURL: URL,
        source: LinkSourceContext,
        preferences: ClickInterceptPreferences,
        activeBrowsers: [BrowserApp],
        rules: [RoutingRule],
        stripTrackingParamsByDefault: Bool
    ) -> ClickInterceptDecision {
        guard preferences.isEnabled, preferences.handoffInAppBrowserWindows else {
            return .passThrough
        }
        guard let scheme = webAreaURL.scheme?.lowercased(),
              allowedSchemes.contains(scheme),
              let host = webAreaURL.host,
              !host.isEmpty
        else { return .passThrough }

        guard let sourceID = source.bundleIdentifier else { return .passThrough }
        let canonical = KnownInAppBrowserApps.canonicalBundleID(for: sourceID)
        guard preferences.alwaysInterceptBundleIDs.contains(canonical)
            || preferences.alwaysInterceptBundleIDs.contains(sourceID)
        else { return .passThrough }

        let cleanedURL = stripTrackingParamsByDefault
            ? URLDisplayFormatter.format(webAreaURL).cleanedURL
            : webAreaURL
        let normalizedSource = LinkSourceContext(
            bundleIdentifier: canonical,
            appName: source.appName,
            origin: .externalClick
        )
        return resolveViaRulesOrPicker(
            originalURL: webAreaURL,
            cleanedURL: cleanedURL,
            source: normalizedSource,
            activeBrowsers: activeBrowsers,
            rules: rules,
            fallbackReason: .inAppBrowserWindowHandoff
        )
    }

    private static func resolveViaRulesOrPicker(
        originalURL: URL,
        cleanedURL: URL,
        source: LinkSourceContext,
        activeBrowsers: [BrowserApp],
        rules: [RoutingRule],
        fallbackReason: InterceptReason
    ) -> ClickInterceptDecision {
        for rule in rules where rule.matches(url: originalURL, source: source) {
            switch rule.action {
            case .alwaysAsk:
                return .interceptToPicker(url: originalURL, reason: fallbackReason)
            case let .openInBrowser(bundleID, profileDir):
                if let browser = activeBrowsers.first(where: { $0.bundleIdentifier == bundleID }) {
                    return .interceptToAutoRoute(
                        browser: browser,
                        profileDirectory: profileDir,
                        url: cleanedURL,
                        reason: fallbackReason
                    )
                }
            case .returnToSourceBrowser:
                break
            }
        }
        return .interceptToPicker(url: originalURL, reason: fallbackReason)
    }
}
