import Foundation

public enum PickerMode: Equatable, Sendable {
    case browsers
    case profiles(browserID: String, loadState: ProfileLoadState, filterQuery: String)
}

public struct PickerState: Equatable, Sendable {
    public var url: URL
    public var browsers: [BrowserApp]
    public var selectedBrowserIndex: Int
    public var selectedProfileIndex: Int
    public var mode: PickerMode
    public var useCleanedURL: Bool
    public var feedbackMessage: String?

    public init(
        url: URL,
        browsers: [BrowserApp],
        selectedBrowserIndex: Int = 0,
        selectedProfileIndex: Int = 0,
        mode: PickerMode = .browsers,
        useCleanedURL: Bool = false,
        feedbackMessage: String? = nil
    ) {
        self.url = url
        self.browsers = browsers
        self.selectedBrowserIndex = selectedBrowserIndex
        self.selectedProfileIndex = selectedProfileIndex
        self.mode = mode
        self.useCleanedURL = useCleanedURL
        self.feedbackMessage = feedbackMessage
    }

    public var formattedURL: FormattedURL {
        URLDisplayFormatter.format(url)
    }

    public var effectiveURL: URL {
        useCleanedURL ? formattedURL.cleanedURL : url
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
}

public enum PickerEffect: Equatable, Sendable {
    case none
    case launch(browser: BrowserApp, profile: BrowserProfile?, url: URL)
    case loadProfiles(browser: BrowserApp)
    case requestProfilePermission(browser: BrowserApp, expectedDirectoryURL: URL)
    case copyURL(URL)
    case persistDefaultProfile(browserBundleID: String, profileDirectory: String)
    case dismiss
}

public enum PickerReducer {
    private static func clearsFeedback(_ input: PickerInput) -> Bool {
        if case .profilesLoaded = input { return false }
        return true
    }

    private static func indexOfDefaultProfile(in profiles: [BrowserProfile]) -> Int {
        profiles.firstIndex(where: \.isDefault) ?? 0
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

    public static func reduce(state: PickerState, input: PickerInput) -> (PickerState, PickerEffect) {
        var state = state

        if clearsFeedback(input) {
            state.feedbackMessage = nil
        }

        switch input {
        case .copyURL:
            let target = state.effectiveURL
            state.feedbackMessage = state.useCleanedURL && state.formattedURL.trackingParameterCount > 0
                ? "Copied clean URL"
                : "Copied URL"
            return (state, .copyURL(target))

        case .toggleCleanURL:
            let count = state.formattedURL.trackingParameterCount
            guard count > 0 else { return (state, .none) }
            state.useCleanedURL.toggle()
            state.feedbackMessage = state.useCleanedURL
                ? "Stripping \(count) tracking \(count == 1 ? "param" : "params")"
                : "Using original URL"
            return (state, .none)

        case let .launchBrowser(slot):
            guard slot >= 1, slot <= state.browsers.count else { return (state, .none) }
            return (state, .launch(browser: state.browsers[slot - 1], profile: nil, url: state.effectiveURL))

        default:
            break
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
            guard !state.browsers.isEmpty,
                  state.selectedBrowserIndex >= 0,
                  state.selectedBrowserIndex < state.browsers.count
            else { return .none }
            return .launch(browser: state.browsers[state.selectedBrowserIndex], profile: nil, url: state.effectiveURL)

        case let .clickBrowser(idx):
            guard idx >= 0, idx < state.browsers.count else { return .none }
            return .launch(browser: state.browsers[idx], profile: nil, url: state.effectiveURL)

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
            let filtered = state.filteredProfiles
            guard case .loaded = loadState,
                  state.selectedProfileIndex >= 0,
                  state.selectedProfileIndex < filtered.count,
                  let browser = state.activeBrowser
            else { return .none }
            return .launch(browser: browser, profile: filtered[state.selectedProfileIndex], url: state.effectiveURL)

        case let .clickProfile(idx):
            let filtered = state.filteredProfiles
            guard case .loaded = loadState,
                  idx >= 0, idx < filtered.count,
                  let browser = state.activeBrowser
            else { return .none }
            return .launch(browser: browser, profile: filtered[idx], url: state.effectiveURL)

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
