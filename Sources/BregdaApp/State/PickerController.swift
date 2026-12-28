import AppKit
import BregdaCore
import Observation
import SwiftUI

public struct LaunchPortalState: Equatable {
    public let id: UUID
    public let browser: BrowserApp
    public let profile: BrowserProfile?
    public let displayTitle: String
    public let displayHost: String
    public let isPreview: Bool

    public init(
        id: UUID = UUID(),
        browser: BrowserApp,
        profile: BrowserProfile?,
        url: URL?,
        isPreview: Bool = false
    ) {
        self.id = id
        self.browser = browser
        self.profile = profile
        if let profile {
            self.displayTitle = "\(browser.name) · \(profile.displayName)"
        } else {
            self.displayTitle = browser.name
        }
        if let url {
            let formatted = URLDisplayFormatter.format(url)
            self.displayHost = formatted.displayHost.isEmpty ? url.absoluteString : formatted.displayHost
        } else {
            self.displayHost = ""
        }
        self.isPreview = isPreview
    }
}

@MainActor
@Observable
public final class PickerController {
    public private(set) var state: PickerState
    public private(set) var sourceContext: LinkSourceContext = LinkSourceContext(origin: .manual)
    public private(set) var browserIcons: [String: NSImage] = [:]
    public private(set) var cachedProfileStates: [String: ProfileLoadState] = [:]
    public private(set) var isPermissionPanelOpen: Bool = false
    public private(set) var copiedFlash: Bool = false
    public private(set) var urlFocusRequestID: Int = 0
    public private(set) var urlSelectAllOnFocus: Bool = false
    public private(set) var urlResignFocusRequestID: Int = 0
    public private(set) var presentationSequence: Int = 0
    public private(set) var launchPortal: LaunchPortalState?
    public private(set) var effectiveMotionProfile: EffectiveMotionProfile = .expressive

    // Optical arrival & Portal Morph motion channels (CLT-safe @Observable state)
    public var arrivalSettled: Bool = true
    public var portalContentOpacity: Double = 0.0
    public var portalContentBlur: CGFloat = 5.0
    public var portalContentScale: CGFloat = 0.94
    public var portalMarkShift: CGFloat = 0.0
    public var portalRimAngle: Double = -55
    public var portalRimOpacity: Double = 0.0

    public let preferences: PreferencesStore
    public let profileRepository: ProfileRepository
    public let launcher: BrowserLauncher

    public var onDismiss: ((_ shouldHideApp: Bool) -> Void)?
    public var onLaunchPortalMorph: ((_ motion: EffectiveMotionProfile) -> Void)?
    public var onOpenPreferences: (() -> Void)?

    private var demoProfileOverrides: [String: ProfileLoadState] = [:]
    private var dismissAfterCopyTask: Task<Void, Never>?
    private var portalMotionTask: Task<Void, Never>?
    private var hoverGate = PointerHoverGate()

    public init(
        preferences: PreferencesStore = PreferencesStore(),
        profileRepository: ProfileRepository? = nil,
        launcher: BrowserLauncher = BrowserLauncher()
    ) {
        self.preferences = preferences
        self.profileRepository = profileRepository ?? ProfileRepository(preferences: preferences)
        self.launcher = launcher
        self.state = PickerState(url: nil, browsers: [])
    }

    public func configureDemoProfiles(_ overrides: [String: ProfileLoadState]) {
        self.demoProfileOverrides = overrides
    }

    public func present(
        url: URL?,
        source: LinkSourceContext = LinkSourceContext(origin: .manual),
        preselectedBrowserIndex: Int = 0,
        ownBundleID: String? = Bundle.main.bundleIdentifier
    ) {
        dismissAfterCopyTask?.cancel()
        portalMotionTask?.cancel()
        copiedFlash = false
        launchPortal = nil
        resetPortalChannels()
        sourceContext = source
        effectiveMotionProfile = EffectiveMotionProfile.resolve(preferences.motionStyle)
        presentationSequence &+= 1

        let discovery = BrowserDiscovery.discoverInstalled(preferences: preferences, ownBundleID: ownBundleID)
        let browsers = discovery.activeBrowsers
        let safeSelectedIndex = browsers.isEmpty ? 0 : min(max(0, preselectedBrowserIndex), browsers.count - 1)

        for browser in browsers {
            if browserIcons[browser.bundleIdentifier] == nil {
                browserIcons[browser.bundleIdentifier] = NSWorkspace.shared.icon(forFile: browser.appURL.path)
            }
        }

        state = PickerState(
            url: url,
            browsers: browsers,
            selectedBrowserIndex: safeSelectedIndex,
            selectedProfileIndex: 0,
            mode: .browsers,
            useCleanedURL: preferences.stripTrackingParamsByDefault,
            isEditingURL: url == nil,
            feedbackMessage: nil
        )

        if url == nil {
            urlSelectAllOnFocus = false
            urlFocusRequestID &+= 1
        } else {
            urlResignFocusRequestID &+= 1
        }

        preloadProfiles(for: browsers)
        hoverGate.lock(at: Self.currentPointerPoint())
    }

    public func cancelLaunchPortal() {
        portalMotionTask?.cancel()
        launchPortal = nil
        resetPortalChannels()
    }

    private func resetPortalChannels() {
        portalContentOpacity = 0.0
        portalContentBlur = 5.0
        portalContentScale = 0.94
        portalMarkShift = 0.0
        portalRimAngle = -55
        portalRimOpacity = 0.0
    }

    public func runArrivalAnimation() {
        let motion = effectiveMotionProfile
        guard motion.isEnabled else {
            arrivalSettled = true
            return
        }
        arrivalSettled = false
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            withAnimation(.spring(response: max(0.20, motion.arrivalDuration), dampingFraction: 0.86)) {
                self.arrivalSettled = true
            }
        }
    }

    public func runPortalMorphAnimation(motion: EffectiveMotionProfile) {
        portalMotionTask?.cancel()
        resetPortalChannels()

        guard motion.isEnabled else {
            portalContentOpacity = 1.0
            portalContentBlur = 0.0
            portalContentScale = 1.0
            portalMarkShift = 1.0
            return
        }

        let collapseDuration = motion.morphCollapseDuration
        let poiseMs = Int(((collapseDuration + motion.morphPoiseHold) * 1000).rounded())
        let ascentDuration = motion.morphAscentDuration

        portalMotionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(35))
            guard !Task.isCancelled else { return }

            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: collapseDuration)) {
                self.portalContentOpacity = 1.0
                self.portalContentBlur = 0.0
                self.portalContentScale = 1.0
            }

            withAnimation(.spring(response: 0.44, dampingFraction: 0.76)) {
                self.portalMarkShift = 1.0
            }

            self.portalRimOpacity = 0.85
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: collapseDuration + motion.morphPoiseHold + 0.16)) {
                self.portalRimAngle = 250
            }

            try? await Task.sleep(for: .milliseconds(max(80, poiseMs - 35)))
            guard !Task.isCancelled else { return }

            withAnimation(.easeIn(duration: ascentDuration * 0.90)) {
                self.portalContentBlur = 4.0
                self.portalContentScale = 0.95
                self.portalRimOpacity = 0.0
            }
        }
    }

    public func setStaticSnapshotReady(portalBrowserIndex: Int? = nil, portalProfile: BrowserProfile? = nil) {
        arrivalSettled = true
        if let idx = portalBrowserIndex, idx >= 0, idx < state.browsers.count {
            let browser = state.browsers[idx]
            launchPortal = LaunchPortalState(
                browser: browser,
                profile: portalProfile,
                url: state.effectiveURL ?? state.url,
                isPreview: true
            )
            portalContentOpacity = 1.0
            portalContentBlur = 0.0
            portalContentScale = 1.0
            portalMarkShift = 1.0
            portalRimAngle = 140
            portalRimOpacity = 0.75
        } else {
            launchPortal = nil
            resetPortalChannels()
        }
    }

    public func triggerPreviewLaunchWarp(for browser: BrowserApp? = nil, profile: BrowserProfile? = nil) {
        let targetBrowser = browser ?? state.activeBrowser ?? state.browsers.first
        guard let targetBrowser else { return }
        if let idx = state.browsers.firstIndex(where: { $0.id == targetBrowser.id }) {
            state.selectedBrowserIndex = idx
        }
        let motion = EffectiveMotionProfile.resolve(preferences.motionStyle)
        effectiveMotionProfile = motion
        let resolvedProfile = profile ?? resolveProfile(directoryName: targetBrowser.defaultProfileDirectory, for: targetBrowser)
        launchPortal = LaunchPortalState(
            browser: targetBrowser,
            profile: resolvedProfile,
            url: state.effectiveURL ?? state.url,
            isPreview: true
        )
        if motion.isEnabled, let onLaunchPortalMorph {
            runPortalMorphAnimation(motion: motion)
            onLaunchPortalMorph(motion)
        } else {
            onDismiss?(false)
            cancelLaunchPortal()
        }
    }

    public func focusURLEditor(selectAll: Bool) {
        guard launchPortal == nil else { return }
        send(.beginEditingURL)
        urlSelectAllOnFocus = selectAll
        urlFocusRequestID &+= 1
    }

    public func pasteURLFromClipboard() {
        guard launchPortal == nil else { return }
        let raw = NSPasteboard.general.string(forType: .string)
            ?? NSPasteboard.general.string(forType: .URL)
            ?? ""
        send(.pasteURL(raw))
    }

    public func send(_ input: PickerInput) {
        guard launchPortal == nil else { return }
        if Self.shouldLockHover(for: input) {
            hoverGate.lock(at: Self.currentPointerPoint())
        }
        let wasEditing = state.isEditingURL
        let (nextState, effect) = PickerReducer.reduce(state: state, input: input)
        state = nextState
        if wasEditing && !state.isEditingURL && effect != .endURLEditing {
            urlResignFocusRequestID &+= 1
        }
        handle(effect)
    }

    public func handleHoverBrowser(_ index: Int, pointerLocation: NSPoint = NSEvent.mouseLocation) {
        guard launchPortal == nil else { return }
        let point = PointerPoint(x: pointerLocation.x, y: pointerLocation.y)
        guard hoverGate.shouldAcceptHover(at: point) else { return }
        send(.hoverBrowser(index))
    }

    public func handleHoverProfile(_ index: Int, pointerLocation: NSPoint = NSEvent.mouseLocation) {
        guard launchPortal == nil else { return }
        let point = PointerPoint(x: pointerLocation.x, y: pointerLocation.y)
        guard hoverGate.shouldAcceptHover(at: point) else { return }
        send(.hoverProfile(index))
    }

    private static func currentPointerPoint() -> PointerPoint {
        let p = NSEvent.mouseLocation
        return PointerPoint(x: p.x, y: p.y)
    }

    private static func shouldLockHover(for input: PickerInput) -> Bool {
        switch input {
        case .moveUp, .moveDown, .drillIn, .back, .escape, .openBrowserProfiles, .selectProfileSlot,
             .typeCharacter, .backspace, .profilesLoaded:
            return true
        default:
            return false
        }
    }

    public func icon(for browser: BrowserApp) -> NSImage {
        if let cached = browserIcons[browser.bundleIdentifier] {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: browser.appURL.path)
        browserIcons[browser.bundleIdentifier] = image
        return image
    }

    public func resolveProfile(directoryName: String?, for browser: BrowserApp) -> BrowserProfile? {
        guard browser.supportsProfiles else { return nil }
        let targetDir = directoryName ?? browser.defaultProfileDirectory
        guard let targetDir, !targetDir.isEmpty else { return nil }

        let loadState: ProfileLoadState
        if let cached = cachedProfileStates[browser.bundleIdentifier] {
            loadState = cached
        } else {
            loadState = loadProfileStateSync(for: browser)
            cachedProfileStates[browser.bundleIdentifier] = loadState
        }

        guard case let .loaded(profiles) = loadState else { return nil }
        return profiles.first(where: { $0.directoryName == targetDir })
    }

    public func profileSummary(for browser: BrowserApp) -> String? {
        guard browser.supportsProfiles else { return nil }
        guard let loadState = cachedProfileStates[browser.bundleIdentifier] else {
            return browser.defaultProfileDirectory.map { "Default: \($0)" }
        }
        switch loadState {
        case let .loaded(profiles):
            guard !profiles.isEmpty else { return "Default profile" }
            let defaultName = profiles.first(where: \.isDefault)?.displayName ?? profiles[0].displayName
            if profiles.count == 1 {
                return defaultName
            }
            return "\(defaultName) · \(profiles.count) profiles"
        case .permissionRequired:
            return "Grant access for profiles"
        case .notFound:
            return "Default profile"
        case .loading, .notSupported, .failed:
            return browser.defaultProfileDirectory.map { "Default: \($0)" }
        }
    }

    public func profileCount(for browser: BrowserApp) -> Int? {
        guard case let .loaded(profiles) = cachedProfileStates[browser.bundleIdentifier] else {
            return nil
        }
        return profiles.count
    }

    public func openPreferences() {
        onOpenPreferences?()
    }

    public func requestPermission(for browser: BrowserApp, expectedDirectoryURL: URL) {
        isPermissionPanelOpen = true
        defer { isPermissionPanelOpen = false }

        let panel = NSOpenPanel()
        panel.title = "Allow Bregda to Read \(browser.name) Profiles"
        panel.message = "Select \(browser.name)’s data folder (containing \"Local State\") so Bregda can list your profiles."
        panel.prompt = "Grant Access"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true

        if FileManager.default.fileExists(atPath: expectedDirectoryURL.path) {
            panel.directoryURL = expectedDirectoryURL
        } else {
            let parent = expectedDirectoryURL.deletingLastPathComponent()
            panel.directoryURL = FileManager.default.fileExists(atPath: parent.path)
                ? parent
                : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        }

        let response = panel.runModal()
        guard response == .OK, let selectedURL = panel.url else { return }

        do {
            try profileRepository.saveGrantedDirectory(selectedURL, for: browser.bundleIdentifier)
            reloadProfiles(for: browser)
        } catch {
            state.feedbackMessage = "Could not save folder access: \(error.localizedDescription)"
        }
    }

    public func reloadProfiles(for browser: BrowserApp) {
        let loaded = loadProfileStateSync(for: browser)
        cachedProfileStates[browser.bundleIdentifier] = loaded
        send(.profilesLoaded(browserID: browser.bundleIdentifier, state: loaded))
    }

    private func preloadProfiles(for browsers: [BrowserApp]) {
        for browser in browsers where browser.supportsProfiles {
            let loaded = loadProfileStateSync(for: browser)
            cachedProfileStates[browser.bundleIdentifier] = loaded
        }
    }

    private func loadProfileStateSync(for browser: BrowserApp) -> ProfileLoadState {
        if let override = demoProfileOverrides[browser.bundleIdentifier] {
            return override
        }
        return profileRepository.loadProfiles(for: browser)
    }

    private func handle(_ effect: PickerEffect) {
        switch effect {
        case .none:
            break

        case let .launch(browser, profile, url):
            // 1. Zero-latency launch on frame 0.
            do {
                try launcher.launch(browser: browser, profile: profile, url: url)
            } catch {
                NSLog("Bregda failed to launch %@: %@", browser.name, error.localizedDescription)
            }

            // 2. Morph the Spotlight panel into a sculpted Departure Capsule above the arriving browser.
            let motion = EffectiveMotionProfile.resolve(preferences.motionStyle)
            effectiveMotionProfile = motion

            if !motion.isEnabled || onLaunchPortalMorph == nil {
                onDismiss?(false)
                return
            }

            let resolvedProfile = profile ?? resolveProfile(directoryName: browser.defaultProfileDirectory, for: browser)
            launchPortal = LaunchPortalState(
                browser: browser,
                profile: resolvedProfile,
                url: url,
                isPreview: false
            )
            runPortalMorphAnimation(motion: motion)
            onLaunchPortalMorph?(motion)

        case let .loadProfiles(browser):
            if let cached = cachedProfileStates[browser.bundleIdentifier] {
                send(.profilesLoaded(browserID: browser.bundleIdentifier, state: cached))
            } else {
                reloadProfiles(for: browser)
            }

        case let .requestProfilePermission(browser, expectedDirectoryURL):
            requestPermission(for: browser, expectedDirectoryURL: expectedDirectoryURL)

        case let .copyURL(url):
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(url.absoluteString, forType: .string)
            copiedFlash = true
            dismissAfterCopyTask?.cancel()
            dismissAfterCopyTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(550))
                guard !Task.isCancelled else { return }
                self?.copiedFlash = false
                self?.onDismiss?(true)
            }

        case let .persistDefaultProfile(browserBundleID, profileDirectory):
            preferences.setDefaultProfileDirectory(profileDirectory, for: browserBundleID)
            if case let .profiles(id, loadState, _) = state.mode, id == browserBundleID {
                cachedProfileStates[browserBundleID] = loadState
            }

        case .dismiss:
            onDismiss?(true)

        case let .focusURLEditor(selectAll):
            urlSelectAllOnFocus = selectAll
            urlFocusRequestID &+= 1

        case .endURLEditing:
            urlResignFocusRequestID &+= 1
        }
    }
}
