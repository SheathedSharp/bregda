import AppKit
import Foundation
import Observation
import BregdaCore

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

    public let preferences: PreferencesStore
    public let profileRepository: ProfileRepository
    public let launcher: BrowserLauncher

    public var onDismiss: ((_ shouldHideApp: Bool) -> Void)?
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
        sourceContext = source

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

    public func focusURLEditor(selectAll: Bool) {
        send(.beginEditingURL)
        urlSelectAllOnFocus = selectAll
        urlFocusRequestID &+= 1
    }

    public func pasteURLFromClipboard() {
        let raw = NSPasteboard.general.string(forType: .string)
            ?? NSPasteboard.general.string(forType: .URL)
            ?? ""
        send(.pasteURL(raw))
    }

    public func send(_ input: PickerInput) {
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
        let point = PointerPoint(x: pointerLocation.x, y: pointerLocation.y)
        guard hoverGate.shouldAcceptHover(at: point) else { return }
        send(.hoverBrowser(index))
    }

    public func handleHoverProfile(_ index: Int, pointerLocation: NSPoint = NSEvent.mouseLocation) {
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
            onDismiss?(false)
            do {
                try launcher.launch(browser: browser, profile: profile, url: url)
            } catch {
                NSLog("Bregda failed to launch %@: %@", browser.name, error.localizedDescription)
            }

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
