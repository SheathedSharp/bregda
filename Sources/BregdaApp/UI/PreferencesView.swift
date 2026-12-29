import AppKit
import BregdaCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

public enum PreferencesTab: String, CaseIterable, Identifiable, Sendable {
    case general = "General"
    case routing = "Routing"
    case intercept = "Intercept"
    case motion = "Motion"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .general: return "safari"
        case .routing: return "arrow.triangle.branch"
        case .intercept: return "hand.tap"
        case .motion: return "sparkles"
        }
    }
}

public struct InterceptAppEntry: Identifiable, Hashable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let displayName: String
    public let isInstalled: Bool
    public let isBuiltInPreset: Bool
    public let appURL: URL?

    public init(
        bundleIdentifier: String,
        displayName: String,
        isInstalled: Bool,
        isBuiltInPreset: Bool,
        appURL: URL? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.isInstalled = isInstalled
        self.isBuiltInPreset = isBuiltInPreset
        self.appURL = appURL
    }
}

public enum DraftRuleActionKind: String, CaseIterable, Identifiable, Sendable {
    case openInBrowser = "Open in Browser"
    case returnToSource = "Return to Source Browser"
    case alwaysAsk = "Always Show Picker"

    public var id: String { rawValue }
}

public struct SourceAppChoice: Identifiable, Hashable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let name: String
    public let appURL: URL?

    public init(bundleIdentifier: String, name: String, appURL: URL? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.appURL = appURL
    }
}

@MainActor
public final class PreferencesViewModel: ObservableObject {
    public static let bookmarkletSnippet =
        "javascript:location.href='bregda://choose?url='+encodeURIComponent(location.href)"

    @Published public var selectedTab: PreferencesTab = .general

    // General & Browsers
    @Published public var discovery: BrowserDiscoveryResult
    @Published public var profileStates: [String: ProfileLoadState] = [:]
    @Published public var isDefaultBrowser: Bool = false
    @Published public var currentDefaultBrowserName: String = "Unknown"
    @Published public var launchAtLogin: Bool = false
    @Published public var stripTrackingByDefault: Bool = false
    @Published public var captureActiveBrowserTabOnShortcut: Bool = true
    @Published public var showExtraHandlers: Bool = false
    @Published public var statusNotice: String?
    @Published public var openPickerShortcut: GlobalShortcut?
    @Published public var hotKeyState: HotKeyRegistrationState = .disabled

    // Smart Routing
    @Published public var inBrowserLinkBehavior: InBrowserLinkBehavior = .returnToSourceBrowser
    @Published public var routingRules: [RoutingRule] = []
    @Published public var draftSourceBundleID: String = ""
    @Published public var draftSourceAppName: String = ""
    @Published public var draftDomainPattern: String = ""
    @Published public var draftActionKind: DraftRuleActionKind = .openInBrowser
    @Published public var draftTargetBrowserID: String = ""
    @Published public var draftTargetProfileDir: String = ""
    @Published public var suggestedSourceApps: [SourceAppChoice] = []
    @Published public var copiedBookmarkletFlash: Bool = false

    // Click Interception (Opt-in)
    @Published public var clickIntercept: ClickInterceptPreferences = ClickInterceptPreferences()
    @Published public var interceptRuntimeState: ClickInterceptRuntimeState = .disabled
    @Published public var isAccessibilityTrusted: Bool = false
    @Published public var interceptAppEntries: [InterceptAppEntry] = []

    // Motion
    @Published public var motionStyle: MotionStyle = .expressive
    @Published public var showWarpHUDOnAutoRoute: Bool = true
    @Published public var systemReduceMotionEnabled: Bool = false
    @Published public var heroMarkShift: CGFloat = 1.0

    public let preferences: PreferencesStore
    public let profileRepository: ProfileRepository
    private let hotKeyManager: GlobalHotKeyManager?
    private let clickInterceptor: LinkClickInterceptor?
    private let ownBundleID: String?
    private let onPreviewLaunchWarp: (() -> Void)?
    private let onPreviewAutoRouteHUD: (() -> Void)?
    public let shortcutRecorderSession = ShortcutRecorderSession()

    public init(
        preferences: PreferencesStore,
        profileRepository: ProfileRepository,
        hotKeyManager: GlobalHotKeyManager? = nil,
        clickInterceptor: LinkClickInterceptor? = nil,
        ownBundleID: String? = Bundle.main.bundleIdentifier,
        onPreviewLaunchWarp: (() -> Void)? = nil,
        onPreviewAutoRouteHUD: (() -> Void)? = nil
    ) {
        self.preferences = preferences
        self.profileRepository = profileRepository
        self.hotKeyManager = hotKeyManager
        self.clickInterceptor = clickInterceptor
        self.ownBundleID = ownBundleID
        self.onPreviewLaunchWarp = onPreviewLaunchWarp
        self.onPreviewAutoRouteHUD = onPreviewAutoRouteHUD
        self.discovery = BrowserDiscovery.discoverInstalled(preferences: preferences, ownBundleID: ownBundleID)
        self.stripTrackingByDefault = preferences.stripTrackingParamsByDefault
        shortcutRecorderSession.notifyChange = { [weak self] in
            self?.objectWillChange.send()
        }
        refresh()
    }

    public func refresh() {
        discovery = BrowserDiscovery.discoverInstalled(preferences: preferences, ownBundleID: ownBundleID)
        stripTrackingByDefault = preferences.stripTrackingParamsByDefault
        captureActiveBrowserTabOnShortcut = preferences.captureActiveBrowserTabOnShortcut
        inBrowserLinkBehavior = preferences.inBrowserLinkBehavior
        routingRules = preferences.routingRules
        clickIntercept = preferences.clickInterceptPreferences
        isAccessibilityTrusted = AXLinkExtractor.isAccessibilityTrusted(prompt: false)
        clickInterceptor?.applyPreferences()
        interceptRuntimeState = clickInterceptor?.state ?? (clickIntercept.isEnabled ? (isAccessibilityTrusted ? .active : .needsAccessibilityPermission) : .disabled)
        motionStyle = preferences.motionStyle
        showWarpHUDOnAutoRoute = preferences.showWarpHUDOnAutoRoute
        systemReduceMotionEnabled = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        openPickerShortcut = preferences.effectiveOpenPickerShortcut
        if let hotKeyManager {
            hotKeyState = hotKeyManager.state
        } else {
            hotKeyState = openPickerShortcut.map { .active($0) } ?? .disabled
        }

        if draftTargetBrowserID.isEmpty
            || !discovery.activeBrowsers.contains(where: { $0.bundleIdentifier == draftTargetBrowserID })
        {
            draftTargetBrowserID = discovery.activeBrowsers.first?.bundleIdentifier ?? ""
            draftTargetProfileDir = ""
        }

        refreshDefaultBrowserStatus()
        refreshLaunchAtLogin()
        refreshSuggestedSourceApps()
        refreshInterceptAppEntries()

        var states: [String: ProfileLoadState] = [:]
        for browser in discovery.activeBrowsers where browser.supportsProfiles {
            states[browser.bundleIdentifier] = profileRepository.loadProfiles(for: browser)
        }
        profileStates = states
    }

    public func refreshDefaultBrowserStatus() {
        guard let httpsURL = URL(string: "https://example.com"),
              let appURL = NSWorkspace.shared.urlForApplication(toOpen: httpsURL),
              let bundle = Bundle(url: appURL)
        else {
            isDefaultBrowser = false
            currentDefaultBrowserName = "Not set"
            return
        }
        let defaultID = bundle.bundleIdentifier
        isDefaultBrowser = (defaultID == ownBundleID && ownBundleID != nil)
            || defaultID == KnownBrowsers.bregdaOwnBundleID
        currentDefaultBrowserName = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? appURL.deletingPathExtension().lastPathComponent
    }

    public func setAsDefaultBrowser() {
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            statusNotice = "Package and run Bregda.app to register as default browser."
            return
        }

        NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "https") { [weak self] error in
            Task { @MainActor in
                if let error {
                    self?.statusNotice = "Default browser update declined: \(error.localizedDescription)"
                    return
                }
                NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "http") { _ in
                    Task { @MainActor in
                        self?.refreshDefaultBrowserStatus()
                        self?.statusNotice = "Bregda is now your default browser."
                    }
                }
            }
        }
    }

    public func moveBrowser(at index: Int, direction: Int) {
        var ids = discovery.activeBrowsers.map(\.bundleIdentifier)
        let target = index + direction
        guard index >= 0, index < ids.count, target >= 0, target < ids.count else { return }
        ids.swapAt(index, target)
        preferences.browserOrder = ids
        refresh()
    }

    public func setHidden(_ hidden: Bool, bundleID: String) {
        var set = preferences.hiddenBundleIDs
        if hidden {
            set.insert(bundleID)
        } else {
            set.remove(bundleID)
        }
        preferences.hiddenBundleIDs = set
        refresh()
    }

    public func setExtraEnabled(_ enabled: Bool, bundleID: String) {
        var set = preferences.enabledExtraBundleIDs
        if enabled {
            set.insert(bundleID)
        } else {
            set.remove(bundleID)
        }
        preferences.enabledExtraBundleIDs = set
        refresh()
    }

    public func defaultProfile(for bundleID: String) -> String {
        preferences.defaultProfileDirectory(for: bundleID) ?? ""
    }

    public func setDefaultProfile(_ directory: String, for bundleID: String) {
        preferences.setDefaultProfileDirectory(directory.isEmpty ? nil : directory, for: bundleID)
        refresh()
    }

    public func grantProfileAccess(for browser: BrowserApp, expectedURL: URL) {
        let panel = NSOpenPanel()
        panel.title = "Allow Bregda to Read \(browser.name) Profiles"
        panel.message = "Select \(browser.name)’s data folder (containing \"Local State\")."
        panel.prompt = "Grant Access"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        if FileManager.default.fileExists(atPath: expectedURL.path) {
            panel.directoryURL = expectedURL
        } else {
            panel.directoryURL = expectedURL.deletingLastPathComponent()
        }

        if panel.runModal() == .OK, let selected = panel.url {
            do {
                try profileRepository.saveGrantedDirectory(selected, for: browser.bundleIdentifier)
                refresh()
                statusNotice = "Granted profile access for \(browser.name)."
            } catch {
                statusNotice = "Failed to save folder access: \(error.localizedDescription)"
            }
        }
    }

    public func setStripTracking(_ enabled: Bool) {
        preferences.stripTrackingParamsByDefault = enabled
        stripTrackingByDefault = enabled
    }

    public func setCaptureActiveBrowserTab(_ enabled: Bool) {
        preferences.captureActiveBrowserTabOnShortcut = enabled
        captureActiveBrowserTabOnShortcut = enabled
    }

    public func setInBrowserLinkBehavior(_ behavior: InBrowserLinkBehavior) {
        preferences.inBrowserLinkBehavior = behavior
        inBrowserLinkBehavior = behavior
    }

    public func setMotionStyle(_ style: MotionStyle) {
        preferences.motionStyle = style
        motionStyle = style
        withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) {
            heroMarkShift = style == .off ? 0.65 : (style == .subtle ? 0.92 : 1.18)
        }
    }

    public func setShowWarpHUDOnAutoRoute(_ enabled: Bool) {
        preferences.showWarpHUDOnAutoRoute = enabled
        showWarpHUDOnAutoRoute = enabled
    }

    public func previewLaunchWarp() {
        onPreviewLaunchWarp?()
    }

    public func previewAutoRouteHUD() {
        onPreviewAutoRouteHUD?()
    }

    // MARK: - Routing Rules Management

    public var canAddDraftRule: Bool {
        let hasSource = !draftSourceBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasDomain = DomainPatternMatcher.normalize(draftDomainPattern) != nil
        guard hasSource || hasDomain else { return false }
        if draftActionKind == .openInBrowser {
            return !draftTargetBrowserID.isEmpty
        }
        return true
    }

    public func loadedProfilesForDraftTargetBrowser() -> [BrowserProfile] {
        guard case let .loaded(profiles) = profileStates[draftTargetBrowserID] else {
            return []
        }
        return profiles
    }

    public func selectDraftSourceApp(bundleID: String) {
        draftSourceBundleID = bundleID
        if bundleID.isEmpty {
            draftSourceAppName = ""
            return
        }
        if let choice = suggestedSourceApps.first(where: { $0.bundleIdentifier == bundleID }) {
            draftSourceAppName = choice.name
        } else if let known = KnownBrowsers.info(for: bundleID) {
            draftSourceAppName = known.displayName
        } else {
            draftSourceAppName = bundleID
        }
    }

    public func chooseSourceApplicationFromDisk() {
        let panel = NSOpenPanel()
        panel.title = "Choose Source Application"
        panel.message = "Select an application (e.g. WeChat, Cursor, Chrome, or a Web App) to match links opened from it."
        panel.prompt = "Select App"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)

        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        guard let bundle = Bundle(url: appURL),
              let bundleID = bundle.bundleIdentifier
        else {
            statusNotice = "Selected item does not have a valid bundle identifier."
            return
        }
        let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? appURL.deletingPathExtension().lastPathComponent

        let choice = SourceAppChoice(bundleIdentifier: bundleID, name: name, appURL: appURL)
        if !suggestedSourceApps.contains(where: { $0.bundleIdentifier == bundleID }) {
            suggestedSourceApps.insert(choice, at: 0)
        }
        draftSourceBundleID = bundleID
        draftSourceAppName = name
    }

    public func addDraftRule() {
        guard canAddDraftRule else { return }
        let action: RoutingAction
        switch draftActionKind {
        case .openInBrowser:
            let profileDir = draftTargetProfileDir.trimmingCharacters(in: .whitespacesAndNewlines)
            action = .openInBrowser(
                bundleID: draftTargetBrowserID,
                profileDirectory: profileDir.isEmpty ? nil : profileDir
            )
        case .returnToSource:
            action = .returnToSourceBrowser
        case .alwaysAsk:
            action = .alwaysAsk
        }

        let rule = RoutingRule(
            isEnabled: true,
            sourceAppBundleID: draftSourceBundleID.isEmpty ? nil : draftSourceBundleID,
            sourceAppName: draftSourceBundleID.isEmpty ? nil : draftSourceAppName,
            domainPattern: draftDomainPattern.isEmpty ? nil : draftDomainPattern,
            action: action
        )
        guard rule.hasMatcher else { return }

        var updated = routingRules
        updated.append(rule)
        preferences.routingRules = updated
        routingRules = updated

        draftSourceBundleID = ""
        draftSourceAppName = ""
        draftDomainPattern = ""
        draftTargetProfileDir = ""
        statusNotice = "Added routing rule: \(rule.conditionSummary)"
    }

    public func toggleRule(_ ruleID: UUID, enabled: Bool) {
        var updated = routingRules
        guard let idx = updated.firstIndex(where: { $0.id == ruleID }) else { return }
        updated[idx].isEnabled = enabled
        preferences.routingRules = updated
        routingRules = updated
    }

    public func moveRule(at index: Int, direction: Int) {
        var updated = routingRules
        let target = index + direction
        guard index >= 0, index < updated.count, target >= 0, target < updated.count else { return }
        updated.swapAt(index, target)
        preferences.routingRules = updated
        routingRules = updated
    }

    public func deleteRule(_ ruleID: UUID) {
        var updated = routingRules
        updated.removeAll(where: { $0.id == ruleID })
        preferences.routingRules = updated
        routingRules = updated
    }

    public func describeAction(_ action: RoutingAction) -> String {
        switch action {
        case let .openInBrowser(bundleID, profileDir):
            let browserName = discovery.activeBrowsers.first(where: { $0.bundleIdentifier == bundleID })?.name
                ?? KnownBrowsers.info(for: bundleID)?.displayName
                ?? bundleID
            if let profileDir, !profileDir.isEmpty {
                if case let .loaded(profiles) = profileStates[bundleID],
                   let profile = profiles.first(where: { $0.directoryName == profileDir })
                {
                    return "\(browserName) · \(profile.displayName)"
                }
                return "\(browserName) · \(profileDir)"
            }
            return browserName
        case .returnToSourceBrowser:
            return "Source Browser"
        case .alwaysAsk:
            return "Always Ask"
        }
    }

    public func icon(forAppBundleID bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: appURL.path)
        }
        return nil
    }

    public func copyBookmarklet() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(Self.bookmarkletSnippet, forType: .string)
        copiedBookmarkletFlash = true
        statusNotice = "Copied bookmarklet — drag or paste it as a bookmark URL in any browser."
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            self?.copiedBookmarkletFlash = false
        }
    }

    // MARK: - Global Shortcut & Startup

    public func setOpenPickerShortcut(_ shortcut: GlobalShortcut?) {
        if let shortcut {
            preferences.openPickerShortcutPreference = .shortcut(shortcut)
        } else {
            preferences.openPickerShortcutPreference = .disabled
        }
        openPickerShortcut = shortcut
        hotKeyManager?.apply(shortcut)
        hotKeyState = hotKeyManager?.state ?? (shortcut.map { .active($0) } ?? .disabled)
    }

    public func resetOpenPickerShortcut() {
        preferences.openPickerShortcutPreference = nil
        let def = GlobalShortcut.defaultOpenPicker
        openPickerShortcut = def
        hotKeyManager?.apply(def)
        hotKeyState = hotKeyManager?.state ?? .active(def)
    }

    public func setShortcutRecording(_ recording: Bool) {
        hotKeyManager?.setSuspended(recording)
        if !recording {
            hotKeyState = hotKeyManager?.state ?? hotKeyState
        }
    }

    public func cancelShortcutRecording() {
        shortcutRecorderSession.stopRecording { [weak self] recording in
            self?.setShortcutRecording(recording)
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLogin()
        } catch {
            statusNotice = "Launch at Login requires Bregda.app in /Applications: \(error.localizedDescription)"
            refreshLaunchAtLogin()
        }
    }

    private func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Click Interception Controls

    public func setClickInterceptEnabled(_ enabled: Bool) {
        var updated = clickIntercept
        updated.isEnabled = enabled
        updateClickInterceptPreferences(updated, promptAccessibilityIfNeeded: enabled)
    }

    public func setClickInterceptModifier(_ modifier: ClickInterceptModifier) {
        var updated = clickIntercept
        updated.modifierTrigger = modifier
        updateClickInterceptPreferences(updated)
    }

    public func setInterceptBrowserRuleMatches(_ enabled: Bool) {
        var updated = clickIntercept
        updated.interceptBrowserRuleMatches = enabled
        updateClickInterceptPreferences(updated)
    }

    public func setInterceptBrowserCrossSiteLinks(_ enabled: Bool) {
        var updated = clickIntercept
        updated.interceptBrowserCrossSiteLinks = enabled
        updateClickInterceptPreferences(updated)
    }

    public func setHandoffInAppBrowserWindows(_ enabled: Bool) {
        var updated = clickIntercept
        updated.handoffInAppBrowserWindows = enabled
        updateClickInterceptPreferences(updated)
    }

    public func setAutoCloseHandedOffInAppWindow(_ enabled: Bool) {
        var updated = clickIntercept
        updated.autoCloseHandedOffInAppWindow = enabled
        updateClickInterceptPreferences(updated)
    }

    public func setAlwaysInterceptApp(_ bundleID: String, enabled: Bool) {
        var updated = clickIntercept
        if enabled {
            updated.alwaysInterceptBundleIDs.insert(bundleID)
        } else {
            updated.alwaysInterceptBundleIDs.remove(bundleID)
        }
        updateClickInterceptPreferences(updated)
    }

    public func removeCustomAlwaysInterceptApp(_ bundleID: String) {
        var updated = clickIntercept
        updated.alwaysInterceptBundleIDs.remove(bundleID)
        updateClickInterceptPreferences(updated)
        refreshInterceptAppEntries()
    }

    public func addCustomAlwaysInterceptAppFromDisk() {
        let panel = NSOpenPanel()
        panel.title = "Add App for Direct Link Interception"
        panel.message = "Select an app whose built-in browser opens links internally (e.g. WeChat, Slack, Notion)."
        panel.prompt = "Add App"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)

        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        guard let bundle = Bundle(url: appURL),
              let bundleID = bundle.bundleIdentifier
        else {
            statusNotice = "Selected item does not have a valid bundle identifier."
            return
        }
        if bundleID == KnownBrowsers.bregdaOwnBundleID || bundleID == ownBundleID {
            statusNotice = "Bregda cannot intercept itself."
            return
        }

        let canonical = KnownInAppBrowserApps.canonicalBundleID(for: bundleID)
        var updated = clickIntercept
        updated.alwaysInterceptBundleIDs.insert(canonical)
        updateClickInterceptPreferences(updated)
        refreshInterceptAppEntries()
        let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? appURL.deletingPathExtension().lastPathComponent
        statusNotice = "Added \(name) to direct link interception."
    }

    public func requestAccessibilityPermission() {
        _ = AXLinkExtractor.isAccessibilityTrusted(prompt: true)
        AXLinkExtractor.openAccessibilitySettings()
        recheckAccessibilityPermission()
    }

    public func recheckAccessibilityPermission() {
        isAccessibilityTrusted = AXLinkExtractor.isAccessibilityTrusted(prompt: false)
        clickInterceptor?.applyPreferences()
        interceptRuntimeState = clickInterceptor?.state ?? (clickIntercept.isEnabled ? (isAccessibilityTrusted ? .active : .needsAccessibilityPermission) : .disabled)
        if isAccessibilityTrusted && clickIntercept.isEnabled {
            statusNotice = "Accessibility granted — link click interception is now active."
        }
    }

    private func updateClickInterceptPreferences(
        _ updated: ClickInterceptPreferences,
        promptAccessibilityIfNeeded: Bool = false
    ) {
        preferences.clickInterceptPreferences = updated
        clickIntercept = updated
        if promptAccessibilityIfNeeded && !AXLinkExtractor.isAccessibilityTrusted(prompt: false) {
            _ = AXLinkExtractor.isAccessibilityTrusted(prompt: true)
        }
        isAccessibilityTrusted = AXLinkExtractor.isAccessibilityTrusted(prompt: false)
        clickInterceptor?.applyPreferences()
        interceptRuntimeState = clickInterceptor?.state ?? (updated.isEnabled ? (isAccessibilityTrusted ? .active : .needsAccessibilityPermission) : .disabled)
    }

    private func refreshInterceptAppEntries() {
        var entries: [InterceptAppEntry] = []
        var seen: Set<String> = []

        for preset in KnownInAppBrowserApps.all {
            let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: preset.bundleIdentifier)
            let isInstalled = appURL != nil
            let isEnabled = clickIntercept.alwaysInterceptBundleIDs.contains(preset.bundleIdentifier)
            if isInstalled || isEnabled {
                let displayName: String
                if let appURL, let bundle = Bundle(url: appURL) {
                    displayName = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                        ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                        ?? preset.displayName
                } else {
                    displayName = preset.displayName
                }
                entries.append(InterceptAppEntry(
                    bundleIdentifier: preset.bundleIdentifier,
                    displayName: displayName,
                    isInstalled: isInstalled,
                    isBuiltInPreset: true,
                    appURL: appURL
                ))
                seen.insert(preset.bundleIdentifier)
            }
        }

        // Include any user-added custom bundle IDs
        let customIDs = clickIntercept.alwaysInterceptBundleIDs.filter { !seen.contains($0) }.sorted()
        for bundleID in customIDs {
            let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            let name: String
            if let appURL, let bundle = Bundle(url: appURL) {
                name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                    ?? appURL.deletingPathExtension().lastPathComponent
            } else {
                name = bundleID
            }
            entries.append(InterceptAppEntry(
                bundleIdentifier: bundleID,
                displayName: name,
                isInstalled: appURL != nil,
                isBuiltInPreset: false,
                appURL: appURL
            ))
        }

        interceptAppEntries = entries
    }

    private func refreshSuggestedSourceApps() {
        var seen: Set<String> = [ownBundleID ?? KnownBrowsers.bregdaOwnBundleID, KnownBrowsers.bregdaOwnBundleID]
        var list: [SourceAppChoice] = []

        // 1. Active browsers first
        for browser in discovery.activeBrowsers {
            if seen.insert(browser.bundleIdentifier).inserted {
                list.append(SourceAppChoice(
                    bundleIdentifier: browser.bundleIdentifier,
                    name: browser.name,
                    appURL: browser.appURL
                ))
            }
        }

        // 2. Currently running regular user apps (WeChat, Cursor, Slack, Terminal, Mail, etc.)
        let runningRegular = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }

        for app in runningRegular {
            guard let id = app.bundleIdentifier, seen.insert(id).inserted else { continue }
            let name = app.localizedName ?? id
            list.append(SourceAppChoice(bundleIdentifier: id, name: name, appURL: app.bundleURL))
        }

        suggestedSourceApps = list
    }
}

// MARK: - Root Preferences View

public struct PreferencesView: View {
    @ObservedObject var viewModel: PreferencesViewModel

    public init(viewModel: PreferencesViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            tabHeaderBar

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch viewModel.selectedTab {
                    case .general:
                        generalTabContent
                    case .routing:
                        routingTabContent
                    case .intercept:
                        interceptTabContent
                    case .motion:
                        motionTabContent
                    }

                    if let notice = viewModel.statusNotice {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 11))
                            Text(notice)
                                .font(.system(size: 11.5))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 560, height: 610)
        .onAppear {
            viewModel.refresh()
        }
    }

    // MARK: - Top Tab Bar

    private var tabHeaderBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                BregdaMarkView(shiftProgress: 1.0)
                    .frame(width: 20, height: 20)
                Text("Bregda")
                    .font(.system(size: 14, weight: .semibold))
            }

            Spacer()

            HStack(spacing: 4) {
                ForEach(PreferencesTab.allCases) { tab in
                    let isSelected = viewModel.selectedTab == tab
                    Button {
                        viewModel.selectedTab = tab
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.38) : Color.clear, lineWidth: 0.75)
                        )
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Tab 1: General & Browsers

    private var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            defaultBrowserCard
            globalShortcutSection
            browserOrderSection
            chromiumProfilesSection
            behaviorSection

            if !viewModel.discovery.extraHandlers.isEmpty {
                extraHandlersSection
            }
        }
    }

    private var defaultBrowserCard: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(viewModel.isDefaultBrowser ? Color.green : Color.orange)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.isDefaultBrowser ? "Bregda is your default browser" : "Default browser: \(viewModel.currentDefaultBrowserName)")
                    .font(.system(size: 13, weight: .semibold))
                Text("Clicking links anywhere opens Bregda’s Spotlight glass picker or smart router.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !viewModel.isDefaultBrowser {
                Button("Set Default") {
                    viewModel.setAsDefaultBrowser()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(cardBackground)
        .overlay(cardBorder)
    }

    private var globalShortcutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "Open Picker & Active Tab Handoff",
                subtitle: "Summon Bregda from any app to move the current browser tab or a copied link"
            )
            VStack(alignment: .leading, spacing: 12) {
                ShortcutRecorderView(
                    shortcut: viewModel.openPickerShortcut,
                    registrationState: viewModel.hotKeyState,
                    session: viewModel.shortcutRecorderSession,
                    onChange: { viewModel.setOpenPickerShortcut($0) },
                    onResetDefault: { viewModel.resetOpenPickerShortcut() },
                    onRecordingChange: { viewModel.setShortcutRecording($0) }
                )

                Divider()

                Toggle(isOn: Binding(
                    get: { viewModel.captureActiveBrowserTabOnShortcut },
                    set: { viewModel.setCaptureActiveBrowserTab($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Read active browser tab URL when summoned from a browser")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("Press your shortcut inside Safari, Chrome, Arc, Brave, Edge, Vivaldi, or Orion to transfer the open page directly.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var browserOrderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Browser Shortcuts", subtitle: "Order determines keys ⌘1–⌘9 (open) and ⌘⇧1–⌘⇧9 (profiles)")

            VStack(spacing: 0) {
                ForEach(Array(viewModel.discovery.activeBrowsers.enumerated()), id: \.element.id) { index, browser in
                    let slotLabel = "⌘\(index + 1)"
                    HStack(spacing: 10) {
                        Text(slotLabel)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 26, minHeight: 20, maxHeight: 20)
                            .padding(.horizontal, 4)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))

                        Image(nsImage: NSWorkspace.shared.icon(forFile: browser.appURL.path))
                            .resizable()
                            .frame(width: 22, height: 22)

                        Text(browser.name)
                            .font(.system(size: 13, weight: .medium))

                        Spacer()

                        Button {
                            viewModel.moveBrowser(at: index, direction: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(.borderless)
                        .disabled(index == 0)

                        Button {
                            viewModel.moveBrowser(at: index, direction: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(.borderless)
                        .disabled(index == viewModel.discovery.activeBrowsers.count - 1)

                        if browser.isKnownBrowser {
                            Button {
                                viewModel.setHidden(true, bundleID: browser.bundleIdentifier)
                            } label: {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("Hide \(browser.name)")
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)

                    if index < viewModel.discovery.activeBrowsers.count - 1 {
                        Divider().padding(.leading, 40)
                    }
                }
            }
            .background(cardBackground)
            .overlay(cardBorder)

            if !viewModel.discovery.hiddenBrowsers.isEmpty {
                HStack(spacing: 6) {
                    Text("Hidden:")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    ForEach(viewModel.discovery.hiddenBrowsers) { browser in
                        Button("Show \(browser.name)") {
                            viewModel.setHidden(false, bundleID: browser.bundleIdentifier)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        }
    }

    private var chromiumProfilesSection: some View {
        let profileBrowsers = viewModel.discovery.activeBrowsers.filter(\.supportsProfiles)
        return VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Chrome & Chromium Profiles", subtitle: "Choose the default profile used when pressing ⌘1–⌘9")

            if profileBrowsers.isEmpty {
                Text("No Chromium browsers installed.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(profileBrowsers) { browser in
                        profileBrowserRow(browser)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func profileBrowserRow(_ browser: BrowserApp) -> some View {
        let state = viewModel.profileStates[browser.bundleIdentifier] ?? .notSupported
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: browser.appURL.path))
                .resizable()
                .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(browser.name)
                    .font(.system(size: 13, weight: .medium))

                switch state {
                case let .loaded(profiles):
                    Text("\(profiles.count) \(profiles.count == 1 ? "profile" : "profiles") available")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                case .permissionRequired:
                    Text("macOS permission needed to read Local State")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                case .notFound:
                    Text("Local State not found yet")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                case let .failed(msg):
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                default:
                    EmptyView()
                }
            }

            Spacer()

            switch state {
            case let .loaded(profiles):
                Picker("", selection: Binding(
                    get: { viewModel.defaultProfile(for: browser.bundleIdentifier) },
                    set: { viewModel.setDefaultProfile($0, for: browser.bundleIdentifier) }
                )) {
                    Text("Browser Active / Default").tag("")
                    ForEach(profiles) { profile in
                        Text(profile.displayName).tag(profile.directoryName)
                    }
                }
                .labelsHidden()
                .frame(width: 185)

            case let .permissionRequired(expectedURL):
                Button("Grant Access") {
                    viewModel.grantProfileAccess(for: browser, expectedURL: expectedURL)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

            case let .notFound(expectedURL):
                Button("Choose Folder…") {
                    viewModel.grantProfileAccess(for: browser, expectedURL: expectedURL)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

            default:
                EmptyView()
            }
        }
        .padding(10)
        .background(cardBackground)
        .overlay(cardBorder)
    }

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Startup & URL Hygiene", subtitle: nil)
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Launch Bregda at Login", isOn: Binding(
                    get: { viewModel.launchAtLogin },
                    set: { viewModel.setLaunchAtLogin($0) }
                ))
                Toggle("Strip tracking parameters (utm_*, fbclid, gclid) by default", isOn: Binding(
                    get: { viewModel.stripTrackingByDefault },
                    set: { viewModel.setStripTracking($0) }
                ))
            }
            .font(.system(size: 12.5))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var extraHandlersSection: some View {
        DisclosureGroup("Other URL Handlers (\(viewModel.discovery.extraHandlers.count))", isExpanded: $viewModel.showExtraHandlers) {
            VStack(spacing: 6) {
                ForEach(viewModel.discovery.extraHandlers) { app in
                    let isEnabled = viewModel.preferences.enabledExtraBundleIDs.contains(app.bundleIdentifier)
                    let label = app.isNativeHandler ? "\(app.name) (matching links only)" : app.name
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.appURL.path))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text(label)
                            .font(.system(size: 12.5))
                        Spacer()
                        Toggle(label, isOn: Binding(
                            get: { isEnabled },
                            set: { viewModel.setExtraEnabled($0, bundleID: app.bundleIdentifier) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.top, 6)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
    }

    // MARK: - Tab 2: Smart Routing

    private var routingTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            inBrowserBehaviorSection
            routingRulesSection
            bookmarkletIntegrationSection
        }
    }

    private var inBrowserBehaviorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "Links Clicked Inside Browsers & Web Apps",
                subtitle: "Choose what happens when Chrome, Safari, or a PWA hands a link to Bregda"
            )

            VStack(spacing: 6) {
                ForEach(InBrowserLinkBehavior.allCases, id: \.self) { option in
                    let isSelected = viewModel.inBrowserLinkBehavior == option
                    Button {
                        viewModel.setInBrowserLinkBehavior(option)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                .padding(.top, 1)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(option.displayName)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    if option == .returnToSourceBrowser {
                                        Text("Recommended")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                Text(option.summary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.10) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.32) : Color.clear, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 6) {
                    Image(systemName: "option")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("Hold ⌥ Option while clicking any link to bypass auto-routing and open the picker.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 6)
                .padding(.top, 2)
            }
            .padding(8)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var routingRulesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                "Auto-Routing Rules",
                subtitle: "Evaluated top-to-bottom before the default in-browser behavior (first match wins)"
            )

            // Existing rules
            if viewModel.routingRules.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                    Text("No custom rules yet. Add a rule below to auto-route specific apps or domains (or carve out Always Ask exceptions).")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(cardBackground)
                .overlay(cardBorder)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.routingRules.enumerated()), id: \.element.id) { index, rule in
                        ruleRow(rule: rule, index: index)
                        if index < viewModel.routingRules.count - 1 {
                            Divider().padding(.leading, 12)
                        }
                    }
                }
                .background(cardBackground)
                .overlay(cardBorder)
            }

            // Inline Add Rule Composer
            addRuleComposerCard
        }
    }

    private func ruleRow(rule: RoutingRule, index: Int) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { viewModel.toggleRule(rule.id, enabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)

            if let sourceIcon = viewModel.icon(forAppBundleID: rule.sourceAppBundleID) {
                Image(nsImage: sourceIcon)
                    .resizable()
                    .frame(width: 18, height: 18)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(rule.conditionSummary)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                    Text(viewModel.describeAction(rule.action))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                viewModel.moveRule(at: index, direction: -1)
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .disabled(index == 0)

            Button {
                viewModel.moveRule(at: index, direction: 1)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .disabled(index == viewModel.routingRules.count - 1)

            Button {
                viewModel.deleteRule(rule.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Delete rule")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var addRuleComposerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Rule")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text("Source App")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 78, alignment: .leading)

                Picker("", selection: Binding(
                    get: { viewModel.draftSourceBundleID },
                    set: { viewModel.selectDraftSourceApp(bundleID: $0) }
                )) {
                    Text("Any Application").tag("")
                    ForEach(viewModel.suggestedSourceApps) { app in
                        Text(app.name).tag(app.bundleIdentifier)
                    }
                }
                .labelsHidden()

                Button("Choose…") {
                    viewModel.chooseSourceApplicationFromDisk()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                Text("Domain")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 78, alignment: .leading)

                TextField("e.g. github.com, *.corp.dev, localhost (optional)", text: $viewModel.draftDomainPattern)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }

            HStack(spacing: 8) {
                Text("Action")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 78, alignment: .leading)

                Picker("", selection: $viewModel.draftActionKind) {
                    ForEach(DraftRuleActionKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .labelsHidden()
            }

            if viewModel.draftActionKind == .openInBrowser {
                HStack(spacing: 8) {
                    Text("Target")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 78, alignment: .leading)

                    Picker("", selection: Binding(
                        get: { viewModel.draftTargetBrowserID },
                        set: { newID in
                            viewModel.draftTargetBrowserID = newID
                            viewModel.draftTargetProfileDir = ""
                        }
                    )) {
                        ForEach(viewModel.discovery.activeBrowsers) { browser in
                            Text(browser.name).tag(browser.bundleIdentifier)
                        }
                    }
                    .labelsHidden()

                    let profiles = viewModel.loadedProfilesForDraftTargetBrowser()
                    if !profiles.isEmpty {
                        Picker("", selection: $viewModel.draftTargetProfileDir) {
                            Text("Default Profile").tag("")
                            ForEach(profiles) { profile in
                                Text(profile.displayName).tag(profile.directoryName)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Add Rule") {
                    viewModel.addDraftRule()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!viewModel.canAddDraftRule)
            }
        }
        .padding(12)
        .background(cardBackground)
        .overlay(cardBorder)
    }

    private var bookmarkletIntegrationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "In-Browser Bookmarklet & bregda:// Scheme",
                subtitle: "Send any webpage from any browser (including Firefox & Zen) straight into Bregda"
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("Create a bookmark in your browser’s bookmarks bar and paste the snippet below as its URL. Clicking it hands the current page straight to Bregda’s picker.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Text(PreferencesViewModel.bookmarkletSnippet)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.05))
                        )

                    Button {
                        viewModel.copyBookmarklet()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.copiedBookmarkletFlash ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(viewModel.copiedBookmarkletFlash ? "Copied" : "Copy")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(12)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    // MARK: - Tab 3: Click Interception (Opt-in)

    private var interceptTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            interceptMasterCard
            interceptModifierSection
            interceptInAppBrowsersSection
            interceptWebBrowsersSection
        }
    }

    private var interceptStatusColor: Color {
        switch viewModel.interceptRuntimeState {
        case .active:
            return .green
        case .needsAccessibilityPermission, .tapCreationFailed:
            return .orange
        case .disabled:
            return Color.secondary.opacity(0.55)
        }
    }

    private var interceptStatusSubtitle: String {
        switch viewModel.interceptRuntimeState {
        case .active:
            return "Active — intercepting configured links before apps open their own built-in browser."
        case .needsAccessibilityPermission:
            return "Accessibility permission required so Bregda can inspect clicked links."
        case .tapCreationFailed:
            return "Could not create macOS event tap — re-grant Accessibility for Bregda in System Settings."
        case .disabled:
            return "Optional. Enable to catch links in WeChat, Chrome, and other apps that bypass the default browser."
        }
    }

    private var interceptMasterCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Circle()
                    .fill(interceptStatusColor)
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Intercept In-App & Browser Link Clicks")
                        .font(.system(size: 13, weight: .semibold))
                    Text(interceptStatusSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("", isOn: Binding(
                    get: { viewModel.clickIntercept.isEnabled },
                    set: { viewModel.setClickInterceptEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            if viewModel.clickIntercept.isEnabled && !viewModel.isAccessibilityTrusted {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.orange)
                    Text("Enable Bregda under System Settings → Privacy & Security → Accessibility.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Check Again") {
                        viewModel.recheckAccessibilityPermission()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("Grant Access…") {
                        viewModel.requestAccessibilityPermission()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(cardBackground)
        .overlay(cardBorder)
    }

    private var interceptModifierSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "Modifier + Click (Any App)",
                subtitle: "Hold this modifier while clicking any URL in Chrome, Safari, WeChat, or any app to open Bregda’s picker"
            )

            HStack(spacing: 12) {
                Text("Trigger")
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
                Picker("", selection: Binding(
                    get: { viewModel.clickIntercept.modifierTrigger },
                    set: { viewModel.setClickInterceptModifier($0) }
                )) {
                    ForEach(ClickInterceptModifier.allCases) { mod in
                        Text(mod.displayName).tag(mod)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
            }
            .padding(12)
            .background(cardBackground)
            .overlay(cardBorder)
            .opacity(viewModel.clickIntercept.isEnabled ? 1 : 0.55)
            .disabled(!viewModel.clickIntercept.isEnabled)
        }
    }

    private var interceptInAppBrowsersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                sectionHeader(
                    "Built-in Browser Apps (Direct Left-Click)",
                    subtitle: "Catch ordinary left-clicks on URLs inside chat & super-apps before their built-in WebView opens"
                )
                Spacer()
                Button("Add App…") {
                    viewModel.addCustomAlwaysInterceptAppFromDisk()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!viewModel.clickIntercept.isEnabled)
            }

            VStack(alignment: .leading, spacing: 0) {
                if viewModel.interceptAppEntries.isEmpty {
                    Text("No built-in browser apps configured yet. Click “Add App…” to pick one.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(12)
                } else {
                    ForEach(Array(viewModel.interceptAppEntries.enumerated()), id: \.element.id) { index, entry in
                        let isOn = viewModel.clickIntercept.alwaysInterceptBundleIDs.contains(entry.bundleIdentifier)
                        HStack(spacing: 10) {
                            if let appURL = entry.appURL {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                                    .resizable()
                                    .frame(width: 22, height: 22)
                            } else {
                                Image(systemName: "app.dashed")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22, height: 22)
                            }

                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.displayName)
                                    .font(.system(size: 12.5, weight: .medium))
                                if !entry.isInstalled {
                                    Text("Not installed")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.tertiary)
                                }
                            }

                            Spacer()

                            if !entry.isBuiltInPreset {
                                Button {
                                    viewModel.removeCustomAlwaysInterceptApp(entry.bundleIdentifier)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .help("Remove \(entry.displayName)")
                            }

                            Toggle("", isOn: Binding(
                                get: { isOn },
                                set: { viewModel.setAlwaysInterceptApp(entry.bundleIdentifier, enabled: $0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)

                        if index < viewModel.interceptAppEntries.count - 1 {
                            Divider().padding(.leading, 44)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 9) {
                    Toggle(isOn: Binding(
                        get: { viewModel.clickIntercept.handoffInAppBrowserWindows },
                        set: { viewModel.setHandoffInAppBrowserWindows($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Also catch link cards & newly opened built-in browser windows")
                                .font(.system(size: 12, weight: .medium))
                            Text("For rich share cards (e.g. WeChat Official Account cards) that hide the URL until the internal WebView opens.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Toggle("Auto-close the built-in browser window after Bregda takes over", isOn: Binding(
                        get: { viewModel.clickIntercept.autoCloseHandedOffInAppWindow },
                        set: { viewModel.setAutoCloseHandedOffInAppWindow($0) }
                    ))
                    .font(.system(size: 11.5))
                    .padding(.leading, 18)
                    .disabled(!viewModel.clickIntercept.handoffInAppBrowserWindows)
                    .opacity(viewModel.clickIntercept.handoffInAppBrowserWindows ? 1 : 0.55)
                }
                .padding(12)
            }
            .background(cardBackground)
            .overlay(cardBorder)
            .opacity(viewModel.clickIntercept.isEnabled ? 1 : 0.55)
            .disabled(!viewModel.clickIntercept.isEnabled)
        }
    }

    private var interceptWebBrowsersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "Inside Web Browsers (Chrome, Safari, Arc…)",
                subtitle: "Direct left-clicks on web pages remain untouched unless one of these rules matches"
            )

            VStack(alignment: .leading, spacing: 11) {
                Toggle(isOn: Binding(
                    get: { viewModel.clickIntercept.interceptBrowserRuleMatches },
                    set: { viewModel.setInterceptBrowserRuleMatches($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Intercept links matching a Routing rule for another browser or profile")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("e.g. Clicking an internal work domain in Safari or Chrome Personal automatically hands off to Chrome Work.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(isOn: Binding(
                    get: { viewModel.clickIntercept.interceptBrowserCrossSiteLinks },
                    set: { viewModel.setInterceptBrowserCrossSiteLinks($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Intercept clicks to external sites (different domain from current page)")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("Same-site navigation stays in your current tab; jumping to a different site opens Bregda’s picker.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text("Editable text fields (address bar, search inputs, compose boxes) and double-clicks are never intercepted.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
            .opacity(viewModel.clickIntercept.isEnabled ? 1 : 0.55)
            .disabled(!viewModel.clickIntercept.isEnabled)
        }
    }

    // MARK: - Tab 4: Motion & Bregda Experience

    private var motionTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            motionHeroCard
            motionStyleSection
            warpHUDSection
            motionPreviewSection
        }
    }

    private var motionHeroCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                    )
                    .frame(width: 48, height: 48)

                BregdaMarkView(shiftProgress: viewModel.heroMarkShift)
                    .frame(width: 28, height: 28)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Bregða Portal Morph & Dynamic Capsule")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("Target browsers launch immediately on frame 0 while Bregda’s monochrome glass smoothly morphs into a sculpted departure capsule and lifts effortlessly away.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .overlay(cardBorder)
    }

    private var motionStyleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "Transition Choreography",
                subtitle: "Controls picker arrival, Chamber Split profile transitions, and Shifted Warp launch glide"
            )

            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: Binding(
                    get: { viewModel.motionStyle },
                    set: { viewModel.setMotionStyle($0) }
                )) {
                    ForEach(MotionStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Text(viewModel.motionStyle.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if viewModel.systemReduceMotionEnabled {
                    HStack(spacing: 6) {
                        Image(systemName: "accessibility")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text("macOS “Reduce Motion” is enabled — Bregda automatically uses instant cuts to honor your system setting.")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                }
            }
            .padding(12)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var warpHUDSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Auto-Route Feedback", subtitle: nil)
            Toggle(isOn: Binding(
                get: { viewModel.showWarpHUDOnAutoRoute },
                set: { viewModel.setShowWarpHUDOnAutoRoute($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show Liquid Glass Warp HUD when auto-routing links")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("Floats gracefully without stealing focus. Hover to pause or click “Switch” to open the full picker.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    private var motionPreviewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "Live Preview",
                subtitle: "Experience the current choreography right on your desktop without opening a real tab"
            )
            HStack(spacing: 10) {
                Button {
                    viewModel.previewLaunchWarp()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10.5))
                        Text("Preview Launch Warp")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    viewModel.previewAutoRouteHUD()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                        Text("Preview Auto-Route HUD")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
            }
            .padding(12)
            .background(cardBackground)
            .overlay(cardBorder)
        }
    }

    // MARK: - Shared Helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(0.04))
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.75)
    }

    private func sectionHeader(_ title: String, subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
