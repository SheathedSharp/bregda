import Foundation

public enum ClickInterceptModifier: String, CaseIterable, Codable, Sendable, Equatable, Identifiable {
    case option
    case controlOption
    case commandOption
    case disabled

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .option:
            return "⌥ Option + Click"
        case .controlOption:
            return "⌃⌥ Control-Option + Click"
        case .commandOption:
            return "⌘⌥ Command-Option + Click"
        case .disabled:
            return "Off"
        }
    }

    public func matches(modifiers: ShortcutModifiers) -> Bool {
        switch self {
        case .option:
            return modifiers == [.option]
        case .controlOption:
            return modifiers == [.control, .option]
        case .commandOption:
            return modifiers == [.command, .option]
        case .disabled:
            return false
        }
    }
}

public struct KnownInAppBrowserApp: Identifiable, Hashable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let displayName: String
    public let helperBundleIdentifiers: [String]

    public init(bundleIdentifier: String, displayName: String, helperBundleIdentifiers: [String] = []) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.helperBundleIdentifiers = helperBundleIdentifiers
    }
}

public enum KnownInAppBrowserApps {
    public static let all: [KnownInAppBrowserApp] = [
        KnownInAppBrowserApp(
            bundleIdentifier: "com.tencent.xinWeChat",
            displayName: "WeChat",
            helperBundleIdentifiers: ["com.tencent.flue.WeChatAppEx", "com.tencent.xinWeChat.WeChatHelper"]
        ),
        KnownInAppBrowserApp(
            bundleIdentifier: "com.tencent.WeWorkMac",
            displayName: "WeCom (企业微信)"
        ),
        KnownInAppBrowserApp(
            bundleIdentifier: "com.tencent.qq",
            displayName: "QQ"
        ),
        KnownInAppBrowserApp(
            bundleIdentifier: "com.alibaba.DingTalkMac",
            displayName: "DingTalk"
        ),
        KnownInAppBrowserApp(
            bundleIdentifier: "com.electron.lark",
            displayName: "Lark / Feishu",
            helperBundleIdentifiers: ["com.bytedance.feishu"]
        ),
    ]

    public static let defaultAlwaysInterceptBundleIDs: Set<String> = [
        "com.tencent.xinWeChat",
        "com.tencent.WeWorkMac",
        "com.tencent.qq",
    ]

    /// Maps helper processes (such as WeChat's `com.tencent.flue.WeChatAppEx`) back to their owning app bundle ID.
    public static func canonicalBundleID(for bundleIdentifier: String) -> String {
        for app in all {
            if app.bundleIdentifier == bundleIdentifier || app.helperBundleIdentifiers.contains(bundleIdentifier) {
                return app.bundleIdentifier
            }
        }
        return bundleIdentifier
    }

    public static func expandedBundleIDs(for enabledCanonicalIDs: Set<String>) -> Set<String> {
        var result = enabledCanonicalIDs
        for app in all where enabledCanonicalIDs.contains(app.bundleIdentifier) {
            for helper in app.helperBundleIdentifiers {
                result.insert(helper)
            }
        }
        return result
    }
}

public struct ClickInterceptPreferences: Codable, Sendable, Equatable {
    /// Master opt-in switch (off by default until the user enables it in Preferences).
    public var isEnabled: Bool
    /// Modifier + left-click trigger that intercepts links in ANY app (Chrome, Safari, WeChat, etc.).
    public var modifierTrigger: ClickInterceptModifier
    /// Canonical bundle IDs whose direct left-clicks on URLs are always intercepted (e.g. WeChat, WeCom, QQ).
    public var alwaysInterceptBundleIDs: Set<String>
    /// When enabled, direct clicks inside browsers (Chrome, Safari...) are intercepted if they match a Smart Routing rule targeting another browser/profile or Always Ask.
    public var interceptBrowserRuleMatches: Bool
    /// When enabled, direct clicks inside browsers to a different registrable site are intercepted into Bregda.
    public var interceptBrowserCrossSiteLinks: Bool
    /// When enabled, newly opened built-in browser windows from always-intercept apps (e.g. WeChat share cards) are handed off to Bregda.
    public var handoffInAppBrowserWindows: Bool
    /// Automatically closes the handed-off in-app built-in browser window after Bregda takes over the URL.
    public var autoCloseHandedOffInAppWindow: Bool

    public init(
        isEnabled: Bool = false,
        modifierTrigger: ClickInterceptModifier = .option,
        alwaysInterceptBundleIDs: Set<String> = KnownInAppBrowserApps.defaultAlwaysInterceptBundleIDs,
        interceptBrowserRuleMatches: Bool = true,
        interceptBrowserCrossSiteLinks: Bool = false,
        handoffInAppBrowserWindows: Bool = true,
        autoCloseHandedOffInAppWindow: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.modifierTrigger = modifierTrigger
        self.alwaysInterceptBundleIDs = alwaysInterceptBundleIDs
        self.interceptBrowserRuleMatches = interceptBrowserRuleMatches
        self.interceptBrowserCrossSiteLinks = interceptBrowserCrossSiteLinks
        self.handoffInAppBrowserWindows = handoffInAppBrowserWindows
        self.autoCloseHandedOffInAppWindow = autoCloseHandedOffInAppWindow
    }
}
