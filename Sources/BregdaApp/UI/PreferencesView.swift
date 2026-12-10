import AppKit
import BregdaCore
import ServiceManagement
import SwiftUI

@MainActor
public final class PreferencesViewModel: ObservableObject {
    @Published public var discovery: BrowserDiscoveryResult
    @Published public var profileStates: [String: ProfileLoadState] = [:]
    @Published public var isDefaultBrowser: Bool = false
    @Published public var currentDefaultBrowserName: String = "Unknown"
    @Published public var launchAtLogin: Bool = false
    @Published public var stripTrackingByDefault: Bool = false
    @Published public var showExtraHandlers: Bool = false
    @Published public var statusNotice: String?
    @Published public var openPickerShortcut: GlobalShortcut?
    @Published public var hotKeyState: HotKeyRegistrationState = .disabled

    public let preferences: PreferencesStore
    public let profileRepository: ProfileRepository
    private let hotKeyManager: GlobalHotKeyManager?
    private let ownBundleID: String?
    public let shortcutRecorderSession = ShortcutRecorderSession()

    public init(
        preferences: PreferencesStore,
        profileRepository: ProfileRepository,
        hotKeyManager: GlobalHotKeyManager? = nil,
        ownBundleID: String? = Bundle.main.bundleIdentifier
    ) {
        self.preferences = preferences
        self.profileRepository = profileRepository
        self.hotKeyManager = hotKeyManager
        self.ownBundleID = ownBundleID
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
        openPickerShortcut = preferences.effectiveOpenPickerShortcut
        if let hotKeyManager {
            hotKeyState = hotKeyManager.state
        } else {
            hotKeyState = openPickerShortcut.map { .active($0) } ?? .disabled
        }
        refreshDefaultBrowserStatus()
        refreshLaunchAtLogin()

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
}

public struct PreferencesView: View {
    @ObservedObject var viewModel: PreferencesViewModel

    public init(viewModel: PreferencesViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                defaultBrowserCard
                globalShortcutSection
                browserOrderSection
                chromiumProfilesSection
                behaviorSection

                if !viewModel.discovery.extraHandlers.isEmpty {
                    extraHandlersSection
                }

                if let notice = viewModel.statusNotice {
                    Text(notice)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            }
            .padding(20)
        }
        .frame(width: 470, height: 540)
        .onAppear {
            viewModel.refresh()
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
                Text("Clicking links anywhere opens Bregda’s Spotlight glass picker.")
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
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private var globalShortcutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "Open Picker Shortcut",
                subtitle: "Summon Bregda from any app to open or tweak a copied URL"
            )
            ShortcutRecorderView(
                shortcut: viewModel.openPickerShortcut,
                registrationState: viewModel.hotKeyState,
                session: viewModel.shortcutRecorderSession,
                onChange: { viewModel.setOpenPickerShortcut($0) },
                onResetDefault: { viewModel.resetOpenPickerShortcut() },
                onRecordingChange: { viewModel.setShortcutRecording($0) }
            )
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75))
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
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75))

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
                .frame(width: 175)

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
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75))
    }

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Behavior", subtitle: nil)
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
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75))
        }
    }

    private var extraHandlersSection: some View {
        DisclosureGroup("Other URL Handlers (\(viewModel.discovery.extraHandlers.count))", isExpanded: $viewModel.showExtraHandlers) {
            VStack(spacing: 6) {
                ForEach(viewModel.discovery.extraHandlers) { app in
                    let isEnabled = viewModel.preferences.enabledExtraBundleIDs.contains(app.bundleIdentifier)
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.appURL.path))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text(app.name)
                            .font(.system(size: 12.5))
                        Spacer()
                        Toggle("", isOn: Binding(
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
