import Foundation

public enum PickerMode: Equatable, Sendable {
    case browsers
    case profiles(browserID: String, loadState: ProfileLoadState, filterQuery: String)
}

public struct PickerState: Equatable, Sendable {
    public var url: URL? {
        didSet { updateNativeApps() }
    }
    public var rawURLText: String
    public var lastValidURL: URL?
    public var isEditingURL: Bool
    public var browsers: [BrowserApp]
    public var selectedBrowserIndex: Int
    public var selectedProfileIndex: Int
    public var mode: PickerMode
    public var useCleanedURL: Bool
    public var feedbackMessage: String?
    private let nativeApps: [BrowserApp]

    public init(
        url: URL?,
        rawURLText: String? = nil,
        browsers: [BrowserApp],
        selectedBrowserIndex: Int = 0,
        selectedProfileIndex: Int = 0,
        mode: PickerMode = .browsers,
        useCleanedURL: Bool = false,
        isEditingURL: Bool = false,
        feedbackMessage: String? = nil
    ) {
        self.url = url
        self.rawURLText = rawURLText ?? url?.absoluteString ?? ""
        self.lastValidURL = url
        self.isEditingURL = isEditingURL
        self.browsers = browsers
        self.nativeApps = browsers.filter(\.isNativeHandler)
        self.selectedBrowserIndex = selectedBrowserIndex
        self.selectedProfileIndex = selectedProfileIndex
        self.mode = mode
        self.useCleanedURL = useCleanedURL
        self.feedbackMessage = feedbackMessage
        updateNativeApps()
    }

    private mutating func updateNativeApps() {
        guard !nativeApps.isEmpty else { return }
        let selected = activeBrowser
        browsers.removeAll(where: \.isNativeHandler)
        let browserCount = browsers.count
        if let url {
            browsers += nativeApps.filter { $0.launchURL(for: url) != nil }
        }
        if let selected, selected.isNativeHandler {
            selectedBrowserIndex = browsers.firstIndex(where: { $0.id == selected.id })
                ?? max(0, browserCount - 1)
        }
    }

    public var formattedURL: FormattedURL? { url.map(URLDisplayFormatter.format) }

    public var effectiveURL: URL? {
        url.map { useCleanedURL ? URLDisplayFormatter.format($0).cleanedURL : $0 }
    }

    public var isURLDraftInvalid: Bool {
        !rawURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && url == nil
    }

    public var activeBrowser: BrowserApp? {
        switch mode {
        case .browsers:
            guard selectedBrowserIndex >= 0, selectedBrowserIndex < browsers.count else { return nil }
            return browsers[selectedBrowserIndex]
        case let .profiles(browserID, _, _):
            return browsers.first { $0.bundleIdentifier == browserID }
        }
    }

    public var filteredProfiles: [BrowserProfile] {
        guard case let .profiles(_, loadState, filterQuery) = mode,
              case let .loaded(profiles) = loadState
        else { return [] }
        return Self.filterProfiles(profiles, query: filterQuery)
    }

    public static func filterProfiles(_ profiles: [BrowserProfile], query: String) -> [BrowserProfile] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return profiles }

        let lowerQuery = trimmed.lowercased()
        let tokens = lowerQuery.split(whereSeparator: { $0.isWhitespace }).map(String.init)

        return profiles.filter { profile in
            let haystack = [
                profile.displayName,
                profile.accountEmail ?? "",
                profile.directoryName,
            ].joined(separator: " ").lowercased()

            if haystack.contains(lowerQuery) { return true }
            var searchStart = haystack.startIndex
            for token in tokens {
                guard let range = haystack[searchStart...].range(of: token) else { return false }
                searchStart = range.upperBound
            }
            return true
        }
    }
}

public enum PickerInput: Sendable, Equatable {
    case launchBrowser(slot: Int)
    case openBrowserProfiles(slot: Int)
    case selectProfileSlot(Int)
    case moveUp
    case moveDown
    case confirm
    case drillIn
    case back
    case escape
    case copyURL
    case toggleCleanURL
    case setDefaultProfile
    case typeCharacter(Character)
    case backspace
    case hoverBrowser(Int)
    case hoverProfile(Int)
    case clickBrowser(Int)
    case clickProfile(Int)
    case profilesLoaded(browserID: String, state: ProfileLoadState)
    case beginEditingURL
    case updateURLDraft(String)
    case commitURLEdit
    case cancelURLEdit
    case pasteURL(String)
}

public enum PickerEffect: Equatable, Sendable {
    case none
    case launch(browser: BrowserApp, profile: BrowserProfile?, url: URL)
    case loadProfiles(browser: BrowserApp)
    case requestProfilePermission(browser: BrowserApp, expectedDirectoryURL: URL)
    case copyURL(URL)
    case persistDefaultProfile(browserBundleID: String, profileDirectory: String)
    case dismiss
    case focusURLEditor(selectAll: Bool)
    case endURLEditing
}

public enum PickerReducer {
    private static func clearsFeedback(_ input: PickerInput) -> Bool {
        if case .profilesLoaded = input { return false }
        return true
    }

    private static func indexOfDefaultProfile(in profiles: [BrowserProfile]) -> Int {
        profiles.firstIndex(where: \.isDefault) ?? 0
    }

    private static func requireEffectiveURL(state: inout PickerState) -> (url: URL?, needsFocus: Bool) {
        if let target = state.effectiveURL {
            if state.isEditingURL {
                if let current = state.url {
                    state.lastValidURL = current
                    state.rawURLText = current.absoluteString
                }
                state.isEditingURL = false
            }
            return (target, false)
        }
        state.isEditingURL = true
        state.feedbackMessage = "Enter a valid URL first"
        return (nil, true)
    }

    private static func drillIntoProfiles(state: inout PickerState, index: Int) -> PickerEffect {
        guard index >= 0, index < state.browsers.count else { return .none }
        let browser = state.browsers[index]
        if browser.supportsProfiles {
            state.selectedBrowserIndex = index
            state.selectedProfileIndex = 0
            state.mode = .profiles(browserID: browser.id, loadState: .loading, filterQuery: "")
            return .loadProfiles(browser: browser)
        }
        state.feedbackMessage = "\(browser.name) does not support profiles"
        return .none
    }

    private static func launchBrowser(_ browser: BrowserApp, state: PickerState, effectiveURL: URL) -> PickerEffect {
        // Native handlers must receive the same encoded input that matched in the picker.
        let url = browser.isNativeHandler ? state.url ?? effectiveURL : effectiveURL
        return .launch(browser: browser, profile: nil, url: url)
    }

    public static func reduce(state: PickerState, input: PickerInput) -> (PickerState, PickerEffect) {
        var state = state

        if clearsFeedback(input) {
            state.feedbackMessage = nil
        }

        switch input {
        case .beginEditingURL:
            if let current = state.url {
                state.lastValidURL = current
            }
            state.isEditingURL = true
            return (state, .none)

        case let .updateURLDraft(text):
            state.rawURLText = text
            state.url = URLInputParser.parse(text)
            return (state, .none)

        case .commitURLEdit:
            if let parsed = URLInputParser.parse(state.rawURLText) {
                state.url = parsed
                state.lastValidURL = parsed
                state.rawURLText = parsed.absoluteString
                state.isEditingURL = false
                return (state, .endURLEditing)
            }
            state.url = nil
            state.isEditingURL = true
            state.feedbackMessage = "Enter a valid URL"
            return (state, .focusURLEditor(selectAll: false))

        case .cancelURLEdit:
            if let previous = state.lastValidURL {
                state.url = previous
                state.rawURLText = previous.absoluteString
                state.isEditingURL = false
                return (state, .endURLEditing)
            }
            return (state, .dismiss)

        case let .pasteURL(raw):
            if let parsed = URLInputParser.parse(raw) {
                state.url = parsed
                state.lastValidURL = parsed
                state.rawURLText = parsed.absoluteString
                state.isEditingURL = false
                state.feedbackMessage = "Loaded URL from clipboard"
                return (state, .endURLEditing)
            }
            state.feedbackMessage = "Clipboard does not contain a valid URL"
            return (state, .none)

        case .copyURL:
            let (target, needsFocus) = requireEffectiveURL(state: &state)
            if needsFocus {
                return (state, .focusURLEditor(selectAll: false))
            }
            guard let target else { return (state, .none) }
            let trackingCount = state.formattedURL?.trackingParameterCount ?? 0
            state.feedbackMessage = state.useCleanedURL && trackingCount > 0
                ? "Copied clean URL"
                : "Copied URL"
            return (state, .copyURL(target))

        case .toggleCleanURL:
            guard let formatted = state.formattedURL, formatted.trackingParameterCount > 0 else {
                return (state, .none)
            }
            let count = formatted.trackingParameterCount
            state.useCleanedURL.toggle()
            state.feedbackMessage = state.useCleanedURL
                ? "Stripping \(count) tracking \(count == 1 ? "param" : "params")"
                : "Using original URL"
            return (state, .none)

        case let .launchBrowser(slot):
            let (target, needsFocus) = requireEffectiveURL(state: &state)
            if needsFocus {
                return (state, .focusURLEditor(selectAll: false))
            }
            guard let target, slot >= 1, slot <= state.browsers.count else { return (state, .none) }
            return (state, launchBrowser(state.browsers[slot - 1], state: state, effectiveURL: target))

        default:
            break
        }

        if case .openBrowserProfiles = input, state.isEditingURL {
            if let url = state.url {
                state.lastValidURL = url
                state.rawURLText = url.absoluteString
                state.isEditingURL = false
            } else {
                state.feedbackMessage = "Enter a valid URL first"
                return (state, .focusURLEditor(selectAll: false))
            }
        }

        let effect: PickerEffect
        switch state.mode {
        case .browsers:
            effect = reduceBrowsers(state: &state, input: input)
        case .profiles:
            effect = reduceProfiles(state: &state, input: input)
        }

        return (state, effect)
    }

    private static func reduceBrowsers(state: inout PickerState, input: PickerInput) -> PickerEffect {
        switch input {
        case let .openBrowserProfiles(slot):
            guard slot >= 1, slot <= state.browsers.count else { return .none }
            return drillIntoProfiles(state: &state, index: slot - 1)

        case .drillIn:
            guard !state.browsers.isEmpty else { return .none }
            return drillIntoProfiles(state: &state, index: state.selectedBrowserIndex)

        case .moveUp:
            guard !state.browsers.isEmpty else { return .none }
            state.selectedBrowserIndex = (state.selectedBrowserIndex - 1 + state.browsers.count) % state.browsers.count
            return .none

        case .moveDown:
            guard !state.browsers.isEmpty else { return .none }
            state.selectedBrowserIndex = (state.selectedBrowserIndex + 1) % state.browsers.count
            return .none

        case .confirm:
            let (target, needsFocus) = requireEffectiveURL(state: &state)
            if needsFocus { return .focusURLEditor(selectAll: false) }
            guard let target,
                  !state.browsers.isEmpty,
                  state.selectedBrowserIndex >= 0,
                  state.selectedBrowserIndex < state.browsers.count
            else { return .none }
            return launchBrowser(state.browsers[state.selectedBrowserIndex], state: state, effectiveURL: target)

        case let .clickBrowser(idx):
            let (target, needsFocus) = requireEffectiveURL(state: &state)
            if needsFocus { return .focusURLEditor(selectAll: false) }
            guard let target, idx >= 0, idx < state.browsers.count else { return .none }
            return launchBrowser(state.browsers[idx], state: state, effectiveURL: target)

        case let .hoverBrowser(idx):
            guard idx >= 0, idx < state.browsers.count else { return .none }
            state.selectedBrowserIndex = idx
            return .none

        case .escape:
            return .dismiss

        default:
            return .none
        }
    }

    private static func reduceProfiles(state: inout PickerState, input: PickerInput) -> PickerEffect {
        guard case let .profiles(browserID, loadState, filterQuery) = state.mode else { return .none }

        switch input {
        case let .profilesLoaded(loadedBrowserID, newState):
            guard loadedBrowserID == browserID else { return .none }
            state.mode = .profiles(browserID: browserID, loadState: newState, filterQuery: filterQuery)
            guard case let .loaded(loaded) = newState else {
                state.selectedProfileIndex = 0
                return .none
            }
            let filtered = PickerState.filterProfiles(loaded, query: filterQuery)
            state.selectedProfileIndex = filtered.isEmpty ? 0 : indexOfDefaultProfile(in: filtered)
            return .none

        case let .openBrowserProfiles(slot):
            guard slot >= 1, slot <= state.browsers.count else { return .none }
            let browser = state.browsers[slot - 1]
            if browser.id == browserID {
                let filtered = state.filteredProfiles
                guard !filtered.isEmpty else { return .none }
                state.selectedProfileIndex = (state.selectedProfileIndex + 1) % filtered.count
                return .none
            }
            return drillIntoProfiles(state: &state, index: slot - 1)

        case let .selectProfileSlot(slot):
            if !filterQuery.isEmpty {
                state.mode = .profiles(browserID: browserID, loadState: loadState, filterQuery: filterQuery + String(slot))
                state.selectedProfileIndex = 0
                return .none
            }
            let filtered = state.filteredProfiles
            guard slot >= 1, slot <= filtered.count else { return .none }
            state.selectedProfileIndex = slot - 1
            return .none

        case let .typeCharacter(ch):
            state.mode = .profiles(browserID: browserID, loadState: loadState, filterQuery: filterQuery + String(ch))
            state.selectedProfileIndex = 0
            return .none

        case .backspace:
            if !filterQuery.isEmpty {
                state.mode = .profiles(
                    browserID: browserID,
                    loadState: loadState,
                    filterQuery: String(filterQuery.dropLast())
                )
                state.selectedProfileIndex = 0
                return .none
            }
            state.mode = .browsers
            return .none

        case .moveUp:
            let filtered = state.filteredProfiles
            guard !filtered.isEmpty else { return .none }
            state.selectedProfileIndex = (state.selectedProfileIndex - 1 + filtered.count) % filtered.count
            return .none

        case .moveDown:
            let filtered = state.filteredProfiles
            guard !filtered.isEmpty else { return .none }
            state.selectedProfileIndex = (state.selectedProfileIndex + 1) % filtered.count
            return .none

        case .confirm:
            if case let .permissionRequired(expectedURL) = loadState, let browser = state.activeBrowser {
                return .requestProfilePermission(browser: browser, expectedDirectoryURL: expectedURL)
            }
            let (target, needsFocus) = requireEffectiveURL(state: &state)
            if needsFocus { return .focusURLEditor(selectAll: false) }
            let filtered = state.filteredProfiles
            guard case .loaded = loadState,
                  let target,
                  state.selectedProfileIndex >= 0,
                  state.selectedProfileIndex < filtered.count,
                  let browser = state.activeBrowser
            else { return .none }
            return .launch(browser: browser, profile: filtered[state.selectedProfileIndex], url: target)

        case let .clickProfile(idx):
            let (target, needsFocus) = requireEffectiveURL(state: &state)
            if needsFocus { return .focusURLEditor(selectAll: false) }
            let filtered = state.filteredProfiles
            guard case .loaded = loadState,
                  let target,
                  idx >= 0, idx < filtered.count,
                  let browser = state.activeBrowser
            else { return .none }
            return .launch(browser: browser, profile: filtered[idx], url: target)

        case let .hoverProfile(idx):
            let filtered = state.filteredProfiles
            guard idx >= 0, idx < filtered.count else { return .none }
            state.selectedProfileIndex = idx
            return .none

        case .setDefaultProfile:
            guard case let .loaded(profiles) = loadState else { return .none }
            let filtered = state.filteredProfiles
            guard state.selectedProfileIndex >= 0,
                  state.selectedProfileIndex < filtered.count
            else { return .none }
            let selected = filtered[state.selectedProfileIndex]
            let updated = profiles.map { p in
                var copy = p
                copy.isDefault = p.directoryName == selected.directoryName
                return copy
            }
            state.mode = .profiles(browserID: browserID, loadState: .loaded(updated), filterQuery: filterQuery)
            if let browserIdx = state.browsers.firstIndex(where: { $0.bundleIdentifier == browserID }) {
                state.browsers[browserIdx].defaultProfileDirectory = selected.directoryName
            }
            state.feedbackMessage = "Default set to \(selected.displayName)"
            return .persistDefaultProfile(browserBundleID: browserID, profileDirectory: selected.directoryName)

        case .escape:
            if !filterQuery.isEmpty {
                state.mode = .profiles(browserID: browserID, loadState: loadState, filterQuery: "")
                state.selectedProfileIndex = 0
                return .none
            }
            state.mode = .browsers
            return .none

        case .back:
            if filterQuery.isEmpty {
                state.mode = .browsers
            }
            return .none

        default:
            return .none
        }
    }
}
