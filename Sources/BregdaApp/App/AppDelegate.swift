import AppKit
import Foundation
import BregdaCore
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private struct PendingIncomingLink {
        let url: URL
        let source: LinkSourceContext
        let isOptionKeyHeld: Bool
    }

    private let preferences = PreferencesStore()
    private let hotKeyManager = GlobalHotKeyManager()
    private let sourceAppResolver = SourceAppResolver()
    private lazy var linkClickInterceptor = LinkClickInterceptor(preferences: preferences)
    private lazy var profileRepository = ProfileRepository(preferences: preferences)
    private lazy var pickerController = PickerController(
        preferences: preferences,
        profileRepository: profileRepository
    )

    private var panel: SpotlightGlassPanel?
    private var warpHUDPanel: BregdaWarpHUDPanel?
    private var preferencesWindow: NSWindow?
    private var preferencesViewModel: PreferencesViewModel?
    private var statusItem: NSStatusItem?

    private var hasFinishedLaunching = false
    private var pendingIncomingLinks: [PendingIncomingLink] = []
    private var activeTabFetchTask: Task<Void, Never>?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        hasFinishedLaunching = true
        NSApp.setActivationPolicy(.accessory)
        installMainMenu()

        setupPickerController()
        setupStatusItem()

        let isTransientCLI = CommandLine.arguments.contains("--render-preview")
            || CommandLine.arguments.contains("--capture-window")
            || CommandLine.arguments.contains("--capture-warp-hud")
        if !isTransientCLI {
            hotKeyManager.onTrigger = { [weak self] in
                self?.togglePickerFromGlobalHotKey()
            }
            hotKeyManager.onStateChange = { [weak self] _ in
                self?.syncOpenPickerMenuItemShortcut()
            }
            hotKeyManager.apply(preferences.effectiveOpenPickerShortcut)
            syncOpenPickerMenuItemShortcut()

            linkClickInterceptor.onInterceptedDecision = { [weak self] decision, source in
                self?.handleInterceptedClickDecision(decision, source: source)
            }
            linkClickInterceptor.onStateChange = { [weak self] _ in
                self?.syncInterceptMenuItem()
            }
            linkClickInterceptor.applyPreferences()
            syncInterceptMenuItem()
        }

        applyLaunchArgumentsIfNeeded()

        if let latest = pendingIncomingLinks.last {
            pendingIncomingLinks.removeAll()
            handleIncomingURL(latest.url, source: latest.source, isOptionKeyHeld: latest.isOptionKeyHeld)
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        activeTabFetchTask?.cancel()
        linkClickInterceptor.stop()
        sourceAppResolver.stop()
        hotKeyManager.unregister()
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        guard let targetURL = urls.last else { return }
        let source = sourceAppResolver.resolveIncomingSource(origin: .externalClick)
        let isOptionHeld = NSEvent.modifierFlags.contains(.option)
        if !hasFinishedLaunching {
            pendingIncomingLinks.append(PendingIncomingLink(url: targetURL, source: source, isOptionKeyHeld: isOptionHeld))
            return
        }
        handleIncomingURL(targetURL, source: source, isOptionKeyHeld: isOptionHeld)
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openPickerFromClipboard()
        }
        return true
    }

    // MARK: - Setup

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(withTitle: "Quit Bregda", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let editMenuItem = NSMenuItem()
        editMenuItem.title = "Edit"
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu

        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]

        editMenu.addItem(NSMenuItem.separator())

        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        NSApp.mainMenu = mainMenu
    }

    private func setupPickerController() {
        pickerController.onDismiss = { [weak self] shouldHide in
            self?.panel?.dismiss(hideApp: shouldHide)
        }
        pickerController.onLaunchPortalMorph = { [weak self] motion in
            self?.panel?.dismissWithPortalMorph(motion: motion)
        }
        pickerController.onOpenPreferences = { [weak self] in
            self?.openPreferences()
        }
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = Self.makeMenuBarMark()
            button.toolTip = "Bregda — Browser Picker"
        }
        item.menu = buildStatusMenu()
        statusItem = item
    }

    /// Draws Bregda's custom shifted-B vector brand mark as an 18x18pt monochrome macOS menu bar template.
    private static func makeMenuBarMark() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { bounds in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            func halfCapsule(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, leftR: CGFloat) -> CGPath {
                let r = h / 2.0
                let p = CGMutablePath()
                p.move(to: CGPoint(x: x + leftR, y: y))
                p.addLine(to: CGPoint(x: x + w - r, y: y))
                p.addArc(center: CGPoint(x: x + w - r, y: y + r), radius: r, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
                p.addLine(to: CGPoint(x: x + leftR, y: y + h))
                p.addArc(center: CGPoint(x: x + leftR, y: y + h - leftR), radius: leftR, startAngle: .pi / 2, endAngle: .pi, clockwise: false)
                p.addLine(to: CGPoint(x: x, y: y + leftR))
                p.addArc(center: CGPoint(x: x + leftR, y: y + leftR), radius: leftR, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: false)
                p.closeSubpath()
                return p
            }

            let h: CGFloat = 5.6
            let gap: CGFloat = 1.4
            let w: CGFloat = 10.2
            let shift: CGFloat = 2.6
            let leftR: CGFloat = 1.1
            let baseX = (bounds.width - (w + shift)) / 2.0 + 0.2
            let botY = (bounds.height - (h * 2 + gap)) / 2.0
            let topY = botY + h + gap

            // Recessed track sliver (36% alpha template)
            ctx.addPath(halfCapsule(x: baseX, y: botY, w: w * 0.65, h: h, leftR: leftR))
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.36).cgColor)
            ctx.fillPath()

            // Upper anchored chamber
            ctx.addPath(halfCapsule(x: baseX, y: topY, w: w, h: h, leftR: leftR))
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()

            // Lower shifted chamber
            ctx.addPath(halfCapsule(x: baseX + shift, y: botY, w: w, h: h, leftR: leftR))
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Bregda"
        return image
    }

    private func buildStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let statusLine = NSMenuItem(title: defaultBrowserStatusTitle(), action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        statusLine.tag = 100
        menu.addItem(statusLine)

        let setDefaultItem = NSMenuItem(
            title: "Set Bregda as Default Browser",
            action: #selector(setAsDefaultBrowserAction),
            keyEquivalent: ""
        )
        setDefaultItem.target = self
        setDefaultItem.tag = 101
        menu.addItem(setDefaultItem)

        menu.addItem(.separator())

        let openClipboardItem = NSMenuItem(
            title: "Open Picker…",
            action: #selector(openPickerFromClipboard),
            keyEquivalent: ""
        )
        openClipboardItem.target = self
        openClipboardItem.tag = 102
        menu.addItem(openClipboardItem)

        let interceptItem = NSMenuItem(
            title: "Intercept In-App Links",
            action: #selector(toggleClickInterceptionFromMenu),
            keyEquivalent: ""
        )
        interceptItem.target = self
        interceptItem.tag = 103
        menu.addItem(interceptItem)

        let prefsItem = NSMenuItem(
            title: "Preferences…",
            action: #selector(openPreferencesAction),
            keyEquivalent: ","
        )
        prefsItem.target = self
        menu.addItem(prefsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Bregda",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        return menu
    }

    // MARK: - Picker Presentation & Smart Routing

    public func handleIncomingURL(
        _ incomingURL: URL,
        source: LinkSourceContext,
        isOptionKeyHeld: Bool = false
    ) {
        activeTabFetchTask?.cancel()

        let effectiveURL: URL
        let effectiveSource: LinkSourceContext
        let forcePicker: Bool

        if let payload = URLInputParser.unwrapBregdaScheme(incomingURL) {
            effectiveURL = payload.targetURL
            effectiveSource = LinkSourceContext(
                bundleIdentifier: source.bundleIdentifier,
                appName: source.appName,
                origin: .bregdaScheme
            )
            forcePicker = payload.forcePicker
        } else {
            effectiveURL = incomingURL
            effectiveSource = source
            forcePicker = false
        }

        let discovery = BrowserDiscovery.discoverInstalled(
            preferences: preferences,
            ownBundleID: Bundle.main.bundleIdentifier
        )

        let decision = RoutingDecisionEngine.decide(
            url: effectiveURL,
            source: effectiveSource,
            activeBrowsers: discovery.activeBrowsers,
            inBrowserLinkBehavior: preferences.inBrowserLinkBehavior,
            rules: preferences.routingRules,
            stripTrackingParamsByDefault: preferences.stripTrackingParamsByDefault,
            isOptionKeyHeld: isOptionKeyHeld,
            forceShowPicker: forcePicker
        )

        switch decision {
        case let .autoRoute(browser, profileDirectory, resolvedURL, reason):
            performAutoRoute(
                browser: browser,
                profileDirectory: profileDirectory,
                url: resolvedURL,
                source: effectiveSource,
                reason: reason
            )

        case let .showPicker(resolvedURL, preselectedIndex, _):
            presentPicker(
                for: resolvedURL,
                source: effectiveSource,
                preselectedBrowserIndex: preselectedIndex
            )
        }
    }

    private func handleInterceptedClickDecision(
        _ decision: ClickInterceptDecision,
        source: LinkSourceContext
    ) {
        switch decision {
        case .passThrough:
            break

        case let .interceptToPicker(url, _):
            let discovery = BrowserDiscovery.discoverInstalled(
                preferences: preferences,
                ownBundleID: Bundle.main.bundleIdentifier
            )
            let preselectedIndex = Self.smartInterceptPreselectIndex(
                source: source,
                activeBrowsers: discovery.activeBrowsers
            )
            presentPicker(
                for: url,
                source: source,
                preselectedBrowserIndex: preselectedIndex
            )

        case let .interceptToAutoRoute(browser, profileDirectory, url, reason):
            let routingReason: RoutingReason
            switch reason {
            case let .matchedBrowserRule(rule):
                routingReason = .matchedRule(rule)
            default:
                routingReason = .defaultPicker
            }
            performAutoRoute(
                browser: browser,
                profileDirectory: profileDirectory,
                url: url,
                source: source,
                reason: routingReason
            )
        }
    }

    private static func smartInterceptPreselectIndex(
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
        return activeBrowsers.firstIndex(where: { $0.bundleIdentifier != hostID }) ?? 0
    }

    @objc private func toggleClickInterceptionFromMenu() {
        var config = preferences.clickInterceptPreferences
        config.isEnabled.toggle()
        preferences.clickInterceptPreferences = config

        if config.isEnabled && !AXLinkExtractor.isAccessibilityTrusted(prompt: true) {
            linkClickInterceptor.applyPreferences()
            syncInterceptMenuItem()
            openPreferences(initialTab: .intercept)
            return
        }

        linkClickInterceptor.applyPreferences()
        syncInterceptMenuItem()
        preferencesViewModel?.refresh()
    }

    private func syncInterceptMenuItem() {
        guard let item = statusItem?.menu?.item(withTag: 103) else { return }
        let enabled = preferences.clickInterceptPreferences.isEnabled
        switch linkClickInterceptor.state {
        case .active:
            item.title = "Intercept In-App Links"
            item.state = .on
        case .needsAccessibilityPermission:
            item.title = "Intercept In-App Links (Needs Permission…)"
            item.state = .mixed
        case .tapCreationFailed:
            item.title = "Intercept In-App Links (Unavailable)"
            item.state = .off
        case .disabled:
            item.title = "Intercept In-App Links"
            item.state = enabled ? .mixed : .off
        }
    }

    private func performAutoRoute(
        browser: BrowserApp,
        profileDirectory: String?,
        url: URL,
        source: LinkSourceContext,
        reason: RoutingReason
    ) {
        // 1. Zero-latency launch on frame 0.
        do {
            try pickerController.launcher.launch(
                browser: browser,
                profileDirectory: profileDirectory,
                url: url
            )
        } catch {
            NSLog("Bregda auto-route launch failed for %@: %@", browser.name, error.localizedDescription)
            presentPicker(for: url, source: source, preselectedBrowserIndex: 0)
            return
        }

        // 2. Present the floating Dynamic Island Liquid Glass capsule so the user sees where the link went
        //    and can click "Switch" to intercept at any time.
        guard preferences.showWarpHUDOnAutoRoute else { return }

        let resolvedProfile = pickerController.resolveProfile(directoryName: profileDirectory, for: browser)
        let (targetLabel, contextLabel) = Self.warpHUDLabels(
            browser: browser,
            profile: resolvedProfile,
            profileDirectory: profileDirectory,
            reason: reason
        )

        let payload = WarpHUDPayload(
            url: url,
            browser: browser,
            browserIcon: pickerController.icon(for: browser),
            profile: resolvedProfile,
            profileDirectoryFallback: profileDirectory,
            targetLabel: targetLabel,
            contextLabel: contextLabel
        )

        presentWarpHUD(payload: payload) { [weak self] in
            self?.presentPicker(for: url, source: source, preselectedBrowserIndex: 0)
        }
    }

    public func presentWarpHUD(
        payload: WarpHUDPayload,
        staticForCapture: Bool = false,
        onSwitch: @escaping () -> Void
    ) {
        if warpHUDPanel == nil {
            warpHUDPanel = BregdaWarpHUDPanel()
        }
        let motion = EffectiveMotionProfile.resolve(preferences.motionStyle)
        warpHUDPanel?.present(
            payload: payload,
            motion: motion,
            staticForCapture: staticForCapture,
            onSwitch: onSwitch
        )
    }

    public func previewLaunchWarpAnimation() {
        warpHUDPanel?.dismissImmediately()
        let sampleURL = URL(string: "https://github.com/apple/swift-evolution/pull/2491")!
        presentPicker(
            for: sampleURL,
            source: LinkSourceContext(bundleIdentifier: "com.apple.Safari", appName: "Safari", origin: .activeBrowserTab),
            preselectedBrowserIndex: 0
        )
        let targetIndex = pickerController.state.browsers.count > 1 ? 1 : 0
        let targetBrowser = pickerController.state.browsers.indices.contains(targetIndex)
            ? pickerController.state.browsers[targetIndex]
            : nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.56) { [weak self] in
            self?.pickerController.triggerPreviewLaunchWarp(for: targetBrowser)
        }
    }

    public func previewAutoRouteWarpHUD() {
        let discovery = BrowserDiscovery.discoverInstalled(
            preferences: preferences,
            ownBundleID: Bundle.main.bundleIdentifier
        )
        let browser = discovery.activeBrowsers.first(where: \.supportsProfiles)
            ?? discovery.activeBrowsers.first
        guard let browser else { return }

        let resolvedProfile = pickerController.resolveProfile(directoryName: browser.defaultProfileDirectory, for: browser)
        let sampleURL = URL(string: "https://github.com/SheathedSharp/bregda")!
        let targetLabel = resolvedProfile.map { "\(browser.name) · \($0.displayName)" } ?? browser.name
        let payload = WarpHUDPayload(
            url: sampleURL,
            browser: browser,
            browserIcon: pickerController.icon(for: browser),
            profile: resolvedProfile,
            profileDirectoryFallback: browser.defaultProfileDirectory,
            targetLabel: targetLabel,
            contextLabel: "Auto-routed",
            isPreview: true
        )
        presentWarpHUD(payload: payload) { [weak self] in
            self?.presentPicker(
                for: sampleURL,
                source: LinkSourceContext(bundleIdentifier: browser.bundleIdentifier, appName: browser.name, origin: .externalClick)
            )
        }
    }

    private static func warpHUDLabels(
        browser: BrowserApp,
        profile: BrowserProfile?,
        profileDirectory: String?,
        reason: RoutingReason
    ) -> (targetLabel: String, contextLabel: String) {
        let targetLabel: String
        if let profileName = profile?.displayName {
            targetLabel = "\(browser.name) · \(profileName)"
        } else if let dir = profileDirectory, !dir.isEmpty {
            targetLabel = "\(browser.name) · \(dir)"
        } else {
            targetLabel = browser.name
        }

        switch reason {
        case let .sourceBrowserAutoReturn(sourceAppName):
            if let sourceAppName, sourceAppName != browser.name {
                return (targetLabel, "From \(sourceAppName)")
            }
            return (targetLabel, "Kept in browser")
        case let .matchedRule(rule):
            if let domain = rule.domainPattern {
                return (targetLabel, "Rule · \(domain)")
            }
            return (targetLabel, "Matched rule")
        default:
            return (targetLabel, "Auto-routed")
        }
    }

    public func presentPicker(
        for url: URL?,
        source: LinkSourceContext = LinkSourceContext(origin: .manual),
        preselectedBrowserIndex: Int = 0
    ) {
        warpHUDPanel?.dismissImmediately()
        if panel == nil {
            panel = SpotlightGlassPanel(controller: pickerController)
        }
        pickerController.present(
            url: url,
            source: source,
            preselectedBrowserIndex: preselectedBrowserIndex
        )
        panel?.presentAnimated()
    }

    @objc private func togglePickerFromGlobalHotKey() {
        if let panel, panel.isVisible, panel.isKeyWindow {
            panel.dismiss(hideApp: true)
            return
        }
        openPickerFromClipboard()
    }

    private func syncOpenPickerMenuItemShortcut() {
        guard let item = statusItem?.menu?.item(withTag: 102) else { return }
        if let shortcut = preferences.effectiveOpenPickerShortcut,
           case .active = hotKeyManager.state
        {
            item.keyEquivalent = shortcut.menuKeyEquivalent
            item.keyEquivalentModifierMask = shortcut.menuKeyEquivalent.isEmpty
                ? []
                : shortcut.modifiers.nsModifierFlags
        } else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
        }
    }

    @objc private func openPickerFromClipboard() {
        activeTabFetchTask?.cancel()

        let frontApp = sourceAppResolver.frontmostExternalApp()
        let hostBundleID = BrowserSourceClassifier.hostBrowserBundleID(for: frontApp?.bundleIdentifier)

        if preferences.captureActiveBrowserTabOnShortcut,
           let bundleID = hostBundleID,
           ActiveBrowserTabReader.isSupported(bundleIdentifier: bundleID)
        {
            let appName = frontApp?.localizedName ?? KnownBrowsers.info(for: bundleID)?.displayName
            activeTabFetchTask = Task { @MainActor [weak self] in
                let tabURL = await ActiveBrowserTabReader.fetchActiveTabURL(for: bundleID)
                guard !Task.isCancelled, let self else { return }
                if let tabURL {
                    let source = LinkSourceContext(
                        bundleIdentifier: bundleID,
                        appName: appName,
                        origin: .activeBrowserTab
                    )
                    let discovery = BrowserDiscovery.discoverInstalled(
                        preferences: self.preferences,
                        ownBundleID: Bundle.main.bundleIdentifier
                    )
                    let decision = RoutingDecisionEngine.decide(
                        url: tabURL,
                        source: source,
                        activeBrowsers: discovery.activeBrowsers,
                        inBrowserLinkBehavior: self.preferences.inBrowserLinkBehavior,
                        rules: self.preferences.routingRules,
                        stripTrackingParamsByDefault: self.preferences.stripTrackingParamsByDefault,
                        forceShowPicker: true
                    )
                    if case let .showPicker(resolvedURL, preselectedIndex, _) = decision {
                        self.presentPicker(
                            for: resolvedURL,
                            source: source,
                            preselectedBrowserIndex: preselectedIndex
                        )
                        return
                    }
                }
                self.presentPickerFromClipboardFallback()
            }
            return
        }

        presentPickerFromClipboardFallback()
    }

    private func presentPickerFromClipboardFallback() {
        if let clipboardURL = readClipboardURL() {
            presentPicker(
                for: clipboardURL,
                source: LinkSourceContext(origin: .clipboard),
                preselectedBrowserIndex: 0
            )
        } else {
            presentPicker(
                for: nil,
                source: LinkSourceContext(origin: .manual),
                preselectedBrowserIndex: 0
            )
        }
    }

    private func readClipboardURL() -> URL? {
        if let text = NSPasteboard.general.string(forType: .string),
           let parsed = URLInputParser.parse(text)
        {
            return parsed
        }
        if let text = NSPasteboard.general.string(forType: .URL),
           let parsed = URLInputParser.parse(text)
        {
            return parsed
        }
        return nil
    }

    // MARK: - Preferences

    @objc private func openPreferencesAction() {
        openPreferences(initialTab: nil)
    }

    public func openPreferences(initialTab: PreferencesTab? = nil) {
        if let existing = preferencesWindow {
            if let initialTab {
                preferencesViewModel?.selectedTab = initialTab
            }
            preferencesViewModel?.refresh()
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let viewModel = PreferencesViewModel(
            preferences: preferences,
            profileRepository: profileRepository,
            hotKeyManager: hotKeyManager,
            clickInterceptor: linkClickInterceptor,
            onPreviewLaunchWarp: { [weak self] in
                self?.previewLaunchWarpAnimation()
            },
            onPreviewAutoRouteHUD: { [weak self] in
                self?.previewAutoRouteWarpHUD()
            }
        )
        if let initialTab {
            viewModel.selectedTab = initialTab
        }
        let hosting = NSHostingController(rootView: PreferencesView(viewModel: viewModel))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Bregda Preferences"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        preferencesViewModel = viewModel
        preferencesWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Default Browser Helpers

    private func isCurrentlyDefaultBrowser() -> Bool {
        guard let url = URL(string: "https://example.com"),
              let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
              let defaultID = Bundle(url: appURL)?.bundleIdentifier
        else { return false }
        return defaultID == Bundle.main.bundleIdentifier || defaultID == KnownBrowsers.bregdaOwnBundleID
    }

    private func defaultBrowserStatusTitle() -> String {
        if isCurrentlyDefaultBrowser() {
            return "✓ Bregda is Default Browser"
        }
        if let url = URL(string: "https://example.com"),
           let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
           let bundle = Bundle(url: appURL)
        {
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? appURL.deletingPathExtension().lastPathComponent
            return "Default Browser: \(name)"
        }
        return "Default Browser: Unknown"
    }

    @objc private func setAsDefaultBrowserAction() {
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            openPreferences()
            return
        }
        NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "https") { _ in
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "http") { _ in }
        }
    }

    // MARK: - CLI Launch Arguments (Testing & Preview Support)

    private func applyLaunchArgumentsIfNeeded() {
        let args = CommandLine.arguments

        if args.contains("--demo-profiles") {
            let demoProfiles: [BrowserProfile] = [
                BrowserProfile(
                    directoryName: "Default",
                    browserBundleID: "com.google.Chrome",
                    displayName: "Personal",
                    accountEmail: "alex@gmail.com",
                    accentColorHex: "#4285F4",
                    isDefault: true,
                    isLastUsed: false,
                    activeTime: 300
                ),
                BrowserProfile(
                    directoryName: "Profile 1",
                    browserBundleID: "com.google.Chrome",
                    displayName: "Work",
                    accountEmail: "alex@acme.dev",
                    accentColorHex: "#10B981",
                    isDefault: false,
                    isLastUsed: true,
                    activeTime: 500
                ),
                BrowserProfile(
                    directoryName: "Profile 2",
                    browserBundleID: "com.google.Chrome",
                    displayName: "Labs & Staging",
                    accountEmail: "dev@staging.internal",
                    accentColorHex: "#F59E0B",
                    isDefault: false,
                    isLastUsed: false,
                    activeTime: 100
                ),
            ]
            pickerController.configureDemoProfiles([
                "com.google.Chrome": .loaded(demoProfiles),
            ])
        }

        if let renderIdx = args.firstIndex(of: "--render-preview"),
           renderIdx + 1 < args.count
        {
            let outDir = URL(fileURLWithPath: args[renderIdx + 1], isDirectory: true)
            renderPreviewSnapshots(to: outDir)
            NSApp.terminate(nil)
            return
        }

        if let captureHUDIdx = args.firstIndex(of: "--capture-warp-hud"),
           captureHUDIdx + 1 < args.count
        {
            let outPath = args[captureHUDIdx + 1]
            let discovery = BrowserDiscovery.discoverInstalled(
                preferences: preferences,
                ownBundleID: Bundle.main.bundleIdentifier
            )
            if let browser = discovery.activeBrowsers.first(where: \.supportsProfiles) ?? discovery.activeBrowsers.first {
                let profile = pickerController.resolveProfile(directoryName: "Profile 1", for: browser)
                    ?? pickerController.resolveProfile(directoryName: browser.defaultProfileDirectory, for: browser)
                let targetLabel = profile.map { "\(browser.name) · \($0.displayName)" } ?? browser.name
                let payload = WarpHUDPayload(
                    url: URL(string: "https://github.com/apple/swift-evolution/pull/2491")!,
                    browser: browser,
                    browserIcon: pickerController.icon(for: browser),
                    profile: profile,
                    profileDirectoryFallback: profile?.directoryName ?? "Work",
                    targetLabel: targetLabel,
                    contextLabel: "Kept in browser",
                    isPreview: true
                )
                presentWarpHUD(payload: payload, staticForCapture: true) {}
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    guard let self, let hud = self.warpHUDPanel else {
                        NSApp.terminate(nil)
                        return
                    }
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    proc.arguments = ["-x", "-o", "-l", String(hud.windowNumber), outPath]
                    try? proc.run()
                    proc.waitUntilExit()
                    NSApp.terminate(nil)
                }
                return
            }
        }

        if let urlFlagIdx = args.firstIndex(of: "--url"),
           urlFlagIdx + 1 < args.count,
           let url = URL(string: args[urlFlagIdx + 1])
        {
            presentPicker(
                for: url,
                source: LinkSourceContext(bundleIdentifier: "com.apple.Safari", appName: "Safari", origin: .activeBrowserTab),
                preselectedBrowserIndex: 0
            )
            if args.contains("--open-profiles"),
               let chromeIdx = pickerController.state.browsers.firstIndex(where: \.supportsProfiles)
            {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    self?.pickerController.send(.openBrowserProfiles(slot: chromeIdx + 1))
                }
            }
            if args.contains("--demo-launch-warp") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
                    self?.pickerController.setStaticSnapshotReady(portalBrowserIndex: 1)
                }
            }
            if let captureIdx = args.firstIndex(of: "--capture-window"),
               captureIdx + 1 < args.count
            {
                let outPath = args[captureIdx + 1]
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    guard let self, let panel = self.panel else {
                        NSApp.terminate(nil)
                        return
                    }
                    print("DIAG:", panel.layoutDiagnostics())
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    proc.arguments = ["-x", "-o", "-l", String(panel.windowNumber), outPath]
                    try? proc.run()
                    proc.waitUntilExit()
                    NSApp.terminate(nil)
                }
            }
        }
    }
    private func renderPreviewSnapshots(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sampleURL = URL(string: "https://github.com/apple/swift-evolution/pull/2491?utm_source=slack&fbclid=demo")!

        func studioBackdrop(dark: Bool) -> some View {
            ZStack {
                LinearGradient(
                    colors: dark
                        ? [Color(red: 0.04, green: 0.045, blue: 0.065), Color(red: 0.09, green: 0.095, blue: 0.13)]
                        : [Color(red: 0.80, green: 0.84, blue: 0.90), Color(red: 0.90, green: 0.91, blue: 0.95)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: dark
                        ? [Color.white.opacity(0.07), Color.clear]
                        : [Color.white.opacity(0.75), Color.clear],
                    center: .top,
                    startRadius: 10,
                    endRadius: 380
                )
            }
        }

        func glassSurface(cornerRadius: CGFloat, dark: Bool) -> some View {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        dark
                            ? Color(red: 0.115, green: 0.12, blue: 0.14, opacity: 0.94)
                            : Color(red: 0.99, green: 0.992, blue: 0.998, opacity: 0.95)
                    )
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: dark
                                ? [Color.white.opacity(0.08), Color.clear, Color.black.opacity(0.18)]
                                : [Color.white.opacity(0.85), Color.clear, Color.black.opacity(0.025)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
        }

        func writeRendered<V: View>(_ view: V, name: String, dark: Bool) {
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let wrapped = view
                .foregroundStyle(dark ? Color.white : Color(red: 0.09, green: 0.10, blue: 0.12))
                .padding(44)
                .background(studioBackdrop(dark: dark))
                .environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.controlActiveState, .key)

            let renderWork = {
                let renderer = ImageRenderer(content: wrapped)
                renderer.scale = 2.0
                if let cgImage = renderer.cgImage {
                    let rep = NSBitmapImageRep(cgImage: cgImage)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        try? png.write(to: dir.appendingPathComponent(name))
                    }
                }
            }

            if let appearance {
                appearance.performAsCurrentDrawingAppearance(renderWork)
            } else {
                renderWork()
            }
        }

        func writePickerSnapshot(name: String, dark: Bool, isPortal: Bool = false) {
            let radius = isPortal ? SpotlightGlassPanel.portalCornerRadius : SpotlightGlassPanel.cornerRadius
            let content = PickerRootView(
                controller: pickerController,
                showFallbackBorder: true,
                useStaticPreviewHeader: true,
                onMeasuredHeightChange: { _ in }
            )
            .background(glassSurface(cornerRadius: radius, dark: dark))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: .black.opacity(dark ? 0.50 : 0.18), radius: 26, y: 14)

            writeRendered(content, name: name, dark: dark)
        }

        // 1. Main browsers picker (Dark & Light)
        pickerController.present(url: sampleURL)
        pickerController.setStaticSnapshotReady()
        writePickerSnapshot(name: "picker-browsers-dark.png", dark: true)
        writePickerSnapshot(name: "picker-browsers-light.png", dark: false)

        // 1b. Active-tab handoff picker
        let chromeIdx = pickerController.state.browsers.firstIndex(where: \.supportsProfiles) ?? 0
        pickerController.present(
            url: sampleURL,
            source: LinkSourceContext(bundleIdentifier: "com.apple.Safari", appName: "Safari", origin: .activeBrowserTab),
            preselectedBrowserIndex: chromeIdx
        )
        pickerController.setStaticSnapshotReady()
        writePickerSnapshot(name: "picker-tab-handoff-dark.png", dark: true)

        // 1c. Sculpted Launch Departure Portal Capsule (Dark & Light)
        let workProfile = pickerController.state.browsers.indices.contains(chromeIdx)
            ? pickerController.resolveProfile(directoryName: "Profile 1", for: pickerController.state.browsers[chromeIdx])
            : nil
        pickerController.setStaticSnapshotReady(portalBrowserIndex: chromeIdx, portalProfile: workProfile)
        writePickerSnapshot(name: "picker-launch-portal-dark.png", dark: true, isPortal: true)
        writePickerSnapshot(name: "picker-launch-portal-light.png", dark: false, isPortal: true)
        pickerController.cancelLaunchPortal()

        // 1d. Dynamic Island Auto-Route Capsule HUD (Dark & Light)
        if let chrome = pickerController.state.browsers.first(where: \.supportsProfiles) ?? pickerController.state.browsers.first {
            let resolvedProfile = pickerController.resolveProfile(directoryName: "Profile 1", for: chrome)
            let targetLabel = resolvedProfile.map { "\(chrome.name) · \($0.displayName)" } ?? chrome.name
            let hudState = WarpHUDState()
            hudState.payload = WarpHUDPayload(
                url: sampleURL,
                browser: chrome,
                browserIcon: pickerController.icon(for: chrome),
                profile: resolvedProfile,
                profileDirectoryFallback: resolvedProfile?.directoryName ?? "Work",
                targetLabel: targetLabel,
                contextLabel: "Kept in browser",
                isPreview: true
            )
            hudState.isExpanded = true
            hudState.contentOpacity = 1.0
            hudState.contentBlur = 0.0
            hudState.markShift = 1.0
            hudState.rimAngle = 140
            hudState.rimOpacity = 0.72

            for (name, dark) in [("warp-hud-dark.png", true), ("warp-hud-light.png", false)] {
                let hudView = BregdaWarpHUDView(
                    state: hudState,
                    showFallbackBorder: true,
                    onHoverChange: { _ in },
                    onSwitch: {}
                )
                .frame(width: BregdaWarpHUDPanel.expandedWidth, height: BregdaWarpHUDPanel.hudHeight)
                .background(glassSurface(cornerRadius: BregdaWarpHUDPanel.cornerRadius, dark: dark))
                .clipShape(Capsule())
                .shadow(color: .black.opacity(dark ? 0.50 : 0.16), radius: 22, y: 12)

                writeRendered(hudView, name: name, dark: dark)
            }
        }

        // 2. Chrome Profiles drawer (⌘⇧2 -> ↓)
        pickerController.present(url: sampleURL)
        pickerController.setStaticSnapshotReady()
        if let chromeIdx = pickerController.state.browsers.firstIndex(where: \.supportsProfiles) {
            pickerController.send(.openBrowserProfiles(slot: chromeIdx + 1))
            pickerController.send(.moveDown)
            writePickerSnapshot(name: "picker-profiles-dark.png", dark: true)

            // 3. Permission required state (real macOS EPERM fallback)
            let chrome = pickerController.state.browsers[chromeIdx]
            let expected = profileRepository.expectedDirectoryURL(for: chrome)
                ?? URL(fileURLWithPath: "/Users/me/Library/Application Support/Google/Chrome")
            pickerController.send(.profilesLoaded(browserID: chrome.id, state: .permissionRequired(expectedDirectoryURL: expected)))
            writePickerSnapshot(name: "picker-permission-dark.png", dark: true)
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    public func menuWillOpen(_ menu: NSMenu) {
        if let statusItem = menu.item(withTag: 100) {
            statusItem.title = defaultBrowserStatusTitle()
        }
        if let setDefaultItem = menu.item(withTag: 101) {
            setDefaultItem.isHidden = isCurrentlyDefaultBrowser()
        }
        syncOpenPickerMenuItemShortcut()
        syncInterceptMenuItem()
    }
}

extension AppDelegate: NSWindowDelegate {
    public func windowDidBecomeKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === preferencesWindow {
            linkClickInterceptor.applyPreferences()
            syncInterceptMenuItem()
            preferencesViewModel?.refresh()
        }
    }

    public func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === preferencesWindow {
            preferencesViewModel?.cancelShortcutRecording()
        }
    }

    public func windowDidResignKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === preferencesWindow {
            preferencesViewModel?.cancelShortcutRecording()
        }
    }
}
