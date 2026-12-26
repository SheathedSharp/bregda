import AppKit
import BregdaCore
import Observation
import SwiftUI

public struct LaunchWarpState: Equatable {
    public let id: UUID
    public let browserID: String
    public let profileID: String?
    public let targetName: String
    public let accentColor: Color
    public let isPreview: Bool

    public init(
        id: UUID = UUID(),
        browserID: String,
        profileID: String?,
        targetName: String,
        accentColor: Color,
        isPreview: Bool = false
    ) {
        self.id = id
        self.browserID = browserID
        self.profileID = profileID
        self.targetName = targetName
        self.accentColor = accentColor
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
    public private(set) var launchWarp: LaunchWarpState?
    public private(set) var effectiveMotionProfile: EffectiveMotionProfile = .expressive
    public var arrivalRevealed: Bool = true
    public var warpProgress: CGFloat = 0
    public var sheenPhase: CGFloat = -0.8
    public var sheenTint: Color = .white
    public var sheenIntensity: Double = 0.22
    public var dividerShimmerPhase: CGFloat = -0.45
    public var dividerShimmerOpacity: Double = 0

    public let preferences: PreferencesStore
    public let profileRepository: ProfileRepository
    public let launcher: BrowserLauncher

    public var onDismiss: ((_ shouldHideApp: Bool) -> Void)?
    public var onLaunchWarp: ((_ motion: EffectiveMotionProfile) -> Void)?
    public var onOpenPreferences: (() -> Void)?

    private var demoProfileOverrides: [String: ProfileLoadState] = [:]
    private var dismissAfterCopyTask: Task<Void, Never>?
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
        copiedFlash = false
        launchWarp = nil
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

    public func cancelLaunchWarp() {
        launchWarp = nil
        warpProgress = 0
    }

    public func runArrivalAnimation() {
        warpProgress = 0
        let motion = effectiveMotionProfile
        guard motion.isEnabled else {
            arrivalRevealed = true
            sheenPhase = -0.8
            return
        }
        arrivalRevealed = false
        sheenTint = currentSelectionAccent
        sheenIntensity = motion.style == .expressive ? 0.24 : 0.14
        sheenPhase = -0.70

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.arrivalRevealed = true
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: motion.specularSweepDuration)) {
                self.sheenPhase = 1.45
            }
        }
    }

    public func runWarpAnimation(accent: Color) {
        let motion = effectiveMotionProfile
        guard motion.isEnabled else {
            warpProgress = 1.0
            return
        }
        warpProgress = 0
        sheenTint = accent
        sheenIntensity = motion.style == .expressive ? 0.42 : 0.24
        sheenPhase = -0.68

        let surgeDuration = max(0.18, motion.launchSurgeHold + motion.launchPanelExitDuration * 0.65)
        withAnimation(.timingCurve(0.14, 1.0, 0.28, 1.0, duration: surgeDuration)) {
            warpProgress = 1.0
        }
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: motion.specularSweepDuration)) {
            sheenPhase = 1.48
        }
    }

    public func runDividerShimmer() {
        let motion = effectiveMotionProfile
        guard motion.isEnabled else { return }
        dividerShimmerPhase = -0.45
        dividerShimmerOpacity = 1.0
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.48)) {
            dividerShimmerPhase = 1.15
            dividerShimmerOpacity = 0.0
        }
    }

    public func setStaticSnapshotReady(withWarp: Bool = false) {
        arrivalRevealed = true
        warpProgress = withWarp ? 0.78 : 0
        sheenPhase = withWarp ? 0.48 : -0.8
        sheenIntensity = withWarp ? 0.34 : 0
    }

    public func triggerPreviewLaunchWarp(for browser: BrowserApp? = nil, profile: BrowserProfile? = nil) {
        let targetBrowser = browser ?? state.activeBrowser ?? state.browsers.first
        guard let targetBrowser else { return }
        if let idx = state.browsers.firstIndex(where: { $0.id == targetBrowser.id }) {
            state.selectedBrowserIndex = idx
        }
        let motion = EffectiveMotionProfile.resolve(preferences.motionStyle)
        effectiveMotionProfile = motion
        let accent = accentColor(for: targetBrowser, profile: profile)
        launchWarp = LaunchWarpState(
            browserID: targetBrowser.id,
            profileID: profile?.id,
            targetName: profile?.displayName ?? targetBrowser.name,
            accentColor: accent,
            isPreview: true
        )
        if motion.isEnabled, let onLaunchWarp {
            onLaunchWarp(motion)
        } else {
            onDismiss?(false)
            launchWarp = nil
        }
    }

    /// Sets static mid-warp visual state for automated visual snapshot verification.
    public func setStaticWarpSnapshotState(browserIndex: Int = 0) {
        guard browserIndex >= 0, browserIndex < state.browsers.count else { return }
        state.selectedBrowserIndex = browserIndex
        let browser = state.browsers[browserIndex]
        effectiveMotionProfile = .expressive
        let accent = accentColor(for: browser, profile: nil)
        launchWarp = LaunchWarpState(
            browserID: browser.id,
            profileID: nil,
            targetName: browser.name,
            accentColor: accent,
            isPreview: true
        )
        sheenTint = accent
        setStaticSnapshotReady(withWarp: true)
    }

    public func focusURLEditor(selectAll: Bool) {
        guard launchWarp == nil else { return }
        send(.beginEditingURL)
        urlSelectAllOnFocus = selectAll
        urlFocusRequestID &+= 1
    }

    public func pasteURLFromClipboard() {
        guard launchWarp == nil else { return }
        let raw = NSPasteboard.general.string(forType: .string)
            ?? NSPasteboard.general.string(forType: .URL)
            ?? ""
        send(.pasteURL(raw))
    }

    public func send(_ input: PickerInput) {
        guard launchWarp == nil else { return }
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
        guard launchWarp == nil else { return }
        let point = PointerPoint(x: pointerLocation.x, y: pointerLocation.y)
        guard hoverGate.shouldAcceptHover(at: point) else { return }
        send(.hoverBrowser(index))
    }

    public func handleHoverProfile(_ index: Int, pointerLocation: NSPoint = NSEvent.mouseLocation) {
        guard launchWarp == nil else { return }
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

    public func accentColor(for browser: BrowserApp, profile: BrowserProfile? = nil) -> Color {
        BrowserTintPalette.accentColor(
            for: browser,
            icon: icon(for: browser),
            profile: profile
        )
    }

    public var currentSelectionAccent: Color {
        if let warp = launchWarp {
            return warp.accentColor
        }
        switch state.mode {
        case .browsers:
            if let browser = state.activeBrowser {
                return accentColor(for: browser)
            }
            return .accentColor
        case .profiles:
            let filtered = state.filteredProfiles
            if let browser = state.activeBrowser {
                let selectedProfile = (state.selectedProfileIndex >= 0 && state.selectedProfileIndex < filtered.count)
                    ? filtered[state.selectedProfileIndex]
                    : nil
                return accentColor(for: browser, profile: selectedProfile)
            }
            return .accentColor
        }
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
            // 1. Zero-latency launch: fire the browser immediately on frame 0.
            do {
                try launcher.launch(browser: browser, profile: profile, url: url)
            } catch {
                NSLog("Bregda failed to launch %@: %@", browser.name, error.localizedDescription)
            }

            // 2. Run the Shifted Slip warp animation floating above the activating browser.
            let motion = EffectiveMotionProfile.resolve(preferences.motionStyle)
            effectiveMotionProfile = motion

            if !motion.isEnabled || onLaunchWarp == nil {
                onDismiss?(false)
                return
            }

            if let idx = state.browsers.firstIndex(where: { $0.id == browser.id }) {
                state.selectedBrowserIndex = idx
            }

            let resolvedProfile = profile ?? resolveProfile(directoryName: browser.defaultProfileDirectory, for: browser)
            let accent = accentColor(for: browser, profile: resolvedProfile)

            launchWarp = LaunchWarpState(
                browserID: browser.id,
                profileID: profile?.id,
                targetName: profile?.displayName ?? browser.name,
                accentColor: accent,
                isPreview: false
            )
            onLaunchWarp?(motion)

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
