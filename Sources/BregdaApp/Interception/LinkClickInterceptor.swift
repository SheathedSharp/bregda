import AppKit
import ApplicationServices
import BregdaCore
import Foundation

public enum ClickInterceptRuntimeState: Equatable, Sendable {
    case disabled
    case needsAccessibilityPermission
    case active
    case tapCreationFailed
}

/// Manages opt-in link click interception across in-app browsers (WeChat, WeCom, QQ, etc.)
/// and web browsers (Chrome, Safari, Arc...) via a fast-filtered `CGEventTap` + `AXUIElement`
/// plus optional `AXObserver` built-in browser window handoff (e.g. WeChat link cards).
@MainActor
public final class LinkClickInterceptor {
    public private(set) var state: ClickInterceptRuntimeState = .disabled

    public var onStateChange: ((ClickInterceptRuntimeState) -> Void)?
    public var onInterceptedDecision: ((ClickInterceptDecision, LinkSourceContext) -> Void)?

    private let preferences: PreferencesStore
    private let extractor = AXLinkExtractor()

    private var eventTap: CFMachPort?
    private var eventTapRunLoopSource: CFRunLoopSource?

    private var swallowNextMouseUp = false
    private var swallowMouseUpDeadline: Date = .distantPast

    private var workspaceObservers: [NSObjectProtocol] = []
    private var axObserversByPID: [pid_t: AXObserver] = [:]
    private var recentHandoffs: [String: Date] = [:]
    private var activeWindowPollTasks: [Task<Void, Never>] = []

    public init(preferences: PreferencesStore) {
        self.preferences = preferences
    }

    public func applyPreferences() {
        let config = preferences.clickInterceptPreferences
        guard config.isEnabled else {
            stop()
            updateState(.disabled)
            return
        }

        guard AXLinkExtractor.isAccessibilityTrusted(prompt: false) else {
            stop()
            updateState(.needsAccessibilityPermission)
            return
        }

        installWorkspaceObserversIfNeeded()
        warmUpRunningApps(config: config)
        syncWindowHandoffObservers(config: config)

        if eventTap == nil {
            if !installEventTap() {
                updateState(.tapCreationFailed)
                return
            }
        } else if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }

        updateState(.active)
    }

    public func stop() {
        swallowNextMouseUp = false
        for task in activeWindowPollTasks {
            task.cancel()
        }
        activeWindowPollTasks.removeAll()
        removeEventTap()
        removeAllAXObservers()
        removeWorkspaceObservers()
    }

    private func updateState(_ newState: ClickInterceptRuntimeState) {
        guard state != newState else { return }
        state = newState
        onStateChange?(newState)
    }

    // MARK: - CGEventTap Lifecycle

    private func installEventTap() -> Bool {
        removeEventTap()

        let mask = (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventTapCallback,
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.eventTapRunLoopSource = source
        return true
    }

    private func removeEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let source = eventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            eventTapRunLoopSource = nil
        }
    }

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let location = event.location
        let flags = event.flags
        let clickState = event.getIntegerValueField(.mouseEventClickState)
        let interceptor = Unmanaged<LinkClickInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
        let shouldSwallow = MainActor.assumeIsolated {
            interceptor.shouldSwallowCGEvent(
                type: type,
                location: location,
                flags: flags,
                clickState: clickState
            )
        }
        return shouldSwallow ? nil : Unmanaged.passUnretained(event)
    }

    private func shouldSwallowCGEvent(
        type: CGEventType,
        location: CGPoint,
        flags: CGEventFlags,
        clickState: Int64
    ) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap, preferences.clickInterceptPreferences.isEnabled {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return false
        }

        if type == .leftMouseUp {
            if swallowNextMouseUp {
                swallowNextMouseUp = false
                if Date() <= swallowMouseUpDeadline {
                    return true
                }
            }
            return false
        }

        guard type == .leftMouseDown else {
            return false
        }

        // Only intercept primary single clicks (never double/triple-click text selection).
        guard clickState <= 1 else {
            return false
        }

        let config = preferences.clickInterceptPreferences
        guard config.isEnabled else {
            return false
        }

        guard let targetPID = AXLinkExtractor.topmostWindowOwnerPID(at: location),
              let runningApp = NSRunningApplication(processIdentifier: targetPID)
        else {
            return false
        }

        let sourceBundleID = runningApp.bundleIdentifier
        let modifiers = Self.shortcutModifiers(from: flags)
        let rules = preferences.routingRules

        // Fast zero-AX pre-filter: skip immediately unless this app + modifier can actually trigger interception.
        guard ClickInterceptEngine.shouldInspectClick(
            sourceBundleID: sourceBundleID,
            modifiers: modifiers,
            preferences: config,
            rules: rules,
            ownBundleID: Bundle.main.bundleIdentifier
        ) else {
            return false
        }

        guard let hit = extractor.extractLink(
            at: location,
            pid: targetPID,
            bundleIdentifier: sourceBundleID
        ) else {
            return false
        }

        let source = LinkSourceContext(
            bundleIdentifier: sourceBundleID,
            appName: runningApp.localizedName,
            origin: .externalClick
        )
        let discovery = BrowserDiscovery.discoverInstalled(
            preferences: preferences,
            ownBundleID: Bundle.main.bundleIdentifier
        )
        let decision = ClickInterceptEngine.decide(
            clickedURL: hit.url,
            pageURL: hit.pageURL,
            source: source,
            modifiers: modifiers,
            preferences: config,
            activeBrowsers: discovery.activeBrowsers,
            rules: rules,
            stripTrackingParamsByDefault: preferences.stripTrackingParamsByDefault
        )

        guard decision != .passThrough else {
            return false
        }

        // Swallow both leftMouseDown and its matching leftMouseUp so the source app never opens its built-in browser/tab.
        swallowNextMouseUp = true
        swallowMouseUpDeadline = Date().addingTimeInterval(2.0)

        let callback = onInterceptedDecision
        DispatchQueue.main.async {
            callback?(decision, source)
        }

        return true
    }

    private static func shortcutModifiers(from flags: CGEventFlags) -> ShortcutModifiers {
        var result = ShortcutModifiers()
        if flags.contains(.maskCommand) { result.insert(.command) }
        if flags.contains(.maskShift) { result.insert(.shift) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskControl) { result.insert(.control) }
        return result
    }

    // MARK: - Workspace & Built-in Browser Window Handoff (WeChat Cards, etc.)

    private func installWorkspaceObserversIfNeeded() {
        guard workspaceObservers.isEmpty else { return }

        let nc = NSWorkspace.shared.notificationCenter
        let launchObs = nc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            MainActor.assumeIsolated {
                self?.handleWorkspaceAppEvent(app)
            }
        }

        let activateObs = nc.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            MainActor.assumeIsolated {
                self?.handleWorkspaceAppEvent(app)
            }
        }

        let terminateObs = nc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            MainActor.assumeIsolated {
                self?.detachAXObserver(for: app.processIdentifier)
                self?.extractor.pruneTerminatedPIDs()
            }
        }

        workspaceObservers = [launchObs, activateObs, terminateObs]
    }

    private func removeWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            nc.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    private func handleWorkspaceAppEvent(_ app: NSRunningApplication) {
        let config = preferences.clickInterceptPreferences
        guard config.isEnabled else { return }

        extractor.enableManualAccessibilityIfNeeded(for: app.processIdentifier, bundleIdentifier: app.bundleIdentifier)

        if config.handoffInAppBrowserWindows, shouldWatchInAppBrowserWindows(for: app.bundleIdentifier, config: config) {
            attachAXObserverIfNeeded(for: app.processIdentifier)
        }
    }

    private func warmUpRunningApps(config: ClickInterceptPreferences) {
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            extractor.enableManualAccessibilityIfNeeded(for: app.processIdentifier, bundleIdentifier: app.bundleIdentifier)
        }
    }

    private func shouldWatchInAppBrowserWindows(
        for bundleIdentifier: String?,
        config: ClickInterceptPreferences
    ) -> Bool {
        guard let id = bundleIdentifier, !id.isEmpty else { return false }
        let expanded = KnownInAppBrowserApps.expandedBundleIDs(for: config.alwaysInterceptBundleIDs)
        return expanded.contains(id)
    }

    private func syncWindowHandoffObservers(config: ClickInterceptPreferences) {
        guard config.isEnabled, config.handoffInAppBrowserWindows else {
            removeAllAXObservers()
            return
        }

        var desiredPIDs: Set<pid_t> = []
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            if shouldWatchInAppBrowserWindows(for: app.bundleIdentifier, config: config) {
                desiredPIDs.insert(app.processIdentifier)
                attachAXObserverIfNeeded(for: app.processIdentifier)
            }
        }

        for existingPID in Array(axObserversByPID.keys) where !desiredPIDs.contains(existingPID) {
            detachAXObserver(for: existingPID)
        }
    }

    private func attachAXObserverIfNeeded(for pid: pid_t) {
        guard pid > 0, axObserversByPID[pid] == nil else { return }

        var observer: AXObserver?
        let createStatus = AXObserverCreate(pid, Self.axObserverCallback, &observer)
        guard createStatus == .success, let observer else { return }

        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(observer, appElement, kAXWindowCreatedNotification as CFString, refcon)
        AXObserverAddNotification(observer, appElement, kAXFocusedWindowChangedNotification as CFString, refcon)

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        axObserversByPID[pid] = observer
    }

    private func detachAXObserver(for pid: pid_t) {
        guard let observer = axObserversByPID.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func removeAllAXObservers() {
        for pid in Array(axObserversByPID.keys) {
            detachAXObserver(for: pid)
        }
    }

    private static let axObserverCallback: AXObserverCallback = { _, element, _, refcon in
        guard let refcon else { return }
        nonisolated(unsafe) let observedElement = element
        let interceptor = Unmanaged<LinkClickInterceptor>.fromOpaque(refcon).takeUnretainedValue()
        MainActor.assumeIsolated {
            interceptor.handleObservedWindow(observedElement)
        }
    }

    private func handleObservedWindow(_ windowElement: AXUIElement) {
        let config = preferences.clickInterceptPreferences
        guard config.isEnabled, config.handoffInAppBrowserWindows else { return }

        var pid: pid_t = 0
        guard AXUIElementGetPid(windowElement, &pid) == .success,
              let app = NSRunningApplication(processIdentifier: pid),
              shouldWatchInAppBrowserWindows(for: app.bundleIdentifier, config: config)
        else { return }

        let bundleID = app.bundleIdentifier
        let appName = app.localizedName
        let windowHash = CFHash(windowElement)

        // Poll briefly as WebKit/CEF often spawns the AXWindow slightly before populating AXWebArea.AXURL.
        let pollDelaysMs = [120, 260, 480, 900]
        let task = Task { @MainActor [weak self] in
            for delay in pollDelaysMs {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, let self else { return }
                let latestConfig = self.preferences.clickInterceptPreferences
                guard latestConfig.isEnabled, latestConfig.handoffInAppBrowserWindows else { return }

                if let webURL = self.extractor.findWebAreaURL(in: windowElement) {
                    self.dispatchWindowHandoff(
                        url: webURL,
                        windowElement: windowElement,
                        pid: pid,
                        windowHash: windowHash,
                        bundleID: bundleID,
                        appName: appName,
                        config: latestConfig
                    )
                    return
                }
            }
        }
        activeWindowPollTasks.append(task)
        if activeWindowPollTasks.count > 12 {
            activeWindowPollTasks.removeAll(where: \.isCancelled)
        }
    }

    private func dispatchWindowHandoff(
        url: URL,
        windowElement: AXUIElement,
        pid: pid_t,
        windowHash: CFHashCode,
        bundleID: String?,
        appName: String?,
        config: ClickInterceptPreferences
    ) {
        let now = Date()
        recentHandoffs = recentHandoffs.filter { now.timeIntervalSince($0.value) < 6.0 }
        let dedupeKey = "\(pid):\(windowHash):\(url.absoluteString)"
        guard recentHandoffs[dedupeKey] == nil else { return }

        let source = LinkSourceContext(
            bundleIdentifier: bundleID,
            appName: appName,
            origin: .externalClick
        )
        let discovery = BrowserDiscovery.discoverInstalled(
            preferences: preferences,
            ownBundleID: Bundle.main.bundleIdentifier
        )
        let decision = ClickInterceptEngine.decideWindowHandoff(
            webAreaURL: url,
            source: source,
            preferences: config,
            activeBrowsers: discovery.activeBrowsers,
            rules: preferences.routingRules,
            stripTrackingParamsByDefault: preferences.stripTrackingParamsByDefault
        )
        guard decision != .passThrough else { return }

        recentHandoffs[dedupeKey] = now

        if config.autoCloseHandedOffInAppWindow {
            extractor.closeWindow(windowElement)
        }

        onInterceptedDecision?(decision, source)
    }
}
