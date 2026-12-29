import Foundation
import Testing
@testable import BregdaCore

@Suite struct PickerReducerTests {
    private func initialState() -> PickerState {
        PickerState(
            url: TestFixtures.sampleURL,
            browsers: [TestFixtures.safari(), TestFixtures.chrome()]
        )
    }

    private func chromeProfiles() -> [BrowserProfile] {
        [
            BrowserProfile(
                directoryName: "Default",
                browserBundleID: "com.google.Chrome",
                displayName: "Personal",
                isDefault: true
            ),
            BrowserProfile(
                directoryName: "Profile 1",
                browserBundleID: "com.google.Chrome",
                displayName: "Work"
            ),
        ]
    }

    @Test func editingFromZoomToTelegramKeepsBrowserSlotsAndResetsSelection() throws {
        let safari = TestFixtures.safari()
        let zoom = TestFixtures.zoom()
        let chat = BrowserApp(
            bundleIdentifier: "com.example.chat", name: "Chat", appURL: TestFixtures.appURL("Chat"),
            supportsProfiles: false, chromiumDataSubpath: nil, isKnownBrowser: false, nativeSchemes: ["tg"]
        )
        let meeting = try #require(URL(string: "https://zoom.us/j/123456789"))
        var state = PickerState(url: meeting, browsers: [safari, chat, zoom], selectedBrowserIndex: 2)
        #expect(state.browsers == [safari, zoom])
        #expect(state.activeBrowser == zoom)

        let message = try #require(URL(string: "https://t.me/example_chat/42"))
        (state, _) = PickerReducer.reduce(state: state, input: .pasteURL(message.absoluteString))
        #expect(state.browsers == [safari, chat])
        #expect(state.activeBrowser == safari)
        let (_, browserEffect) = PickerReducer.reduce(state: state, input: .confirm)
        #expect(browserEffect == .launch(browser: safari, profile: nil, url: message))

        let (_, chatEffect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 2))
        #expect(chatEffect == .launch(browser: chat, profile: nil, url: message))
        let nativeURL = try #require(URL(string: "tg://resolve?domain=example_chat&post=42"))
        #expect(BrowserLaunchPlan.build(
            browser: chat, explicitProfile: nil, url: message, isBrowserAlreadyRunning: false, executableURL: nil
        ) == .workspaceOpenURL(appURL: chat.appURL, url: nativeURL))

        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft("https://t.me/login/12345"))
        #expect(state.browsers == [safari])
    }

    @Test func zoomAvailabilityFollowsEditingCancellationAndPasting() throws {
        let safari = TestFixtures.safari()
        let zoom = TestFixtures.zoom()
        let meeting = try #require(URL(string: "https://zoom.us/j/123456789"))
        let unsupported = "https://zoom.us/my/example"
        var state = PickerState(url: meeting, browsers: [safari, zoom])
        #expect(state.browsers == [safari, zoom])
        #expect(state.activeBrowser == safari)

        (state, _) = PickerReducer.reduce(state: state, input: .hoverBrowser(1))
        (state, _) = PickerReducer.reduce(state: state, input: .beginEditingURL)
        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft(unsupported))
        #expect(state.browsers == [safari])
        #expect(state.activeBrowser == safari)
        let (_, unavailable) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 2))
        #expect(unavailable == .none)

        (state, _) = PickerReducer.reduce(state: state, input: .cancelURLEdit)
        #expect(state.browsers == [safari, zoom])
        (state, _) = PickerReducer.reduce(state: state, input: .pasteURL(unsupported))
        #expect(state.browsers == [safari])
        (state, _) = PickerReducer.reduce(state: state, input: .pasteURL(meeting.absoluteString))
        #expect(state.browsers == [safari, zoom])
    }

    @Test func zoomUsesOriginalPasswordWhileBrowserUsesExistingCleanURL() throws {
        let safari = TestFixtures.safari()
        let chrome = TestFixtures.chrome()
        let zoom = TestFixtures.zoom()
        let meeting = try #require(URL(string: "https://zoom.us/j/123456789?pwd=a%2Bb&utm_source=test"))
        let cleaned = URLDisplayFormatter.format(meeting).cleanedURL
        var state = PickerState(
            url: nil, browsers: [safari, chrome, zoom], useCleanedURL: true, isEditingURL: true
        )
        #expect(state.browsers == [safari, chrome])
        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft(meeting.absoluteString))
        (state, _) = PickerReducer.reduce(state: state, input: .commitURLEdit)
        #expect(state.browsers == [safari, chrome, zoom])
        #expect(cleaned != meeting)

        state.selectedBrowserIndex = 2
        for input in [PickerInput.confirm, .clickBrowser(2), .launchBrowser(slot: 3)] {
            let (_, effect) = PickerReducer.reduce(state: state, input: input)
            #expect(effect == .launch(browser: zoom, profile: nil, url: meeting))
        }
        let (_, browserEffect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 2))
        #expect(browserEffect == .launch(browser: chrome, profile: nil, url: cleaned))
    }

    @Test func editingToRegistrationLinkLeavesOriginalURLAvailableInBrowser() throws {
        let safari = TestFixtures.safari()
        let zoom = TestFixtures.zoom()
        let meeting = try #require(URL(string: "https://zoom.us/j/123456789?pwd=a%2Bb"))
        let registrationLink = try #require(URL(string: "https://zoom.us/j/123456789?pwd=a%2Bb&tk=registration"))
        var state = PickerState(url: meeting, browsers: [safari, zoom], selectedBrowserIndex: 1)
        #expect(state.activeBrowser == zoom)

        (state, _) = PickerReducer.reduce(state: state, input: .beginEditingURL)
        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft(registrationLink.absoluteString))
        #expect(state.browsers == [safari])
        #expect(state.activeBrowser == safari)

        let (_, effect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 1))
        #expect(effect == .launch(browser: safari, profile: nil, url: registrationLink))
    }

    @Test func digitOneLaunchesSafari() {
        var state = initialState()
        let (newState, effect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 1))
        state = newState
        #expect(state.mode == .browsers)
        guard case let .launch(browser, profile, url) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(browser.bundleIdentifier == "com.apple.Safari")
        #expect(profile == nil)
        #expect(url == TestFixtures.sampleURL)
    }

    @Test func digitTwoLaunchesChromeDefault() {
        let (state, effect) = PickerReducer.reduce(state: initialState(), input: .launchBrowser(slot: 2))
        guard case let .launch(browser, profile, _) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(browser.bundleIdentifier == "com.google.Chrome")
        #expect(profile == nil)
        #expect(state.feedbackMessage == nil)
    }

    @Test func commandTwoLoadsChromeProfiles() {
        let (state, effect) = PickerReducer.reduce(state: initialState(), input: .openBrowserProfiles(slot: 2))
        guard case let .profiles(browserID, loadState, filter) = state.mode else {
            Issue.record("Expected profiles mode")
            return
        }
        #expect(browserID == "com.google.Chrome")
        #expect(loadState == .loading)
        #expect(filter == "")
        guard case let .loadProfiles(browser) = effect else {
            Issue.record("Expected loadProfiles")
            return
        }
        #expect(browser.bundleIdentifier == "com.google.Chrome")
    }

    @Test func profileNavigationAndConfirm() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        (state, _) = PickerReducer.reduce(state: state, input: .moveDown)
        let (_, effect) = PickerReducer.reduce(state: state, input: .confirm)
        guard case let .launch(_, profile, _) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(profile?.directoryName == "Profile 1")
    }

    @Test func digitSelectProfileThenConfirm() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        (state, _) = PickerReducer.reduce(state: state, input: .selectProfileSlot(2))
        let (_, effect) = PickerReducer.reduce(state: state, input: .confirm)
        guard case let .launch(_, profile, _) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(profile?.directoryName == "Profile 1")
    }

    @Test func fuzzyTypingThenConfirm() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        (state, _) = PickerReducer.reduce(state: state, input: .typeCharacter("w"))
        (state, _) = PickerReducer.reduce(state: state, input: .typeCharacter("o"))
        #expect(state.filteredProfiles.count == 1)
        let (_, effect) = PickerReducer.reduce(state: state, input: .confirm)
        guard case let .launch(_, profile, _) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(profile?.displayName == "Work")
    }

    @Test func commandTwoCyclesProfiles() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        let start = state.selectedProfileIndex
        let step = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        state = step.0
        #expect(step.1 == .none)
        #expect(state.selectedProfileIndex == (start + 1) % 2)
    }

    @Test func commandOneOnSafariShowsFeedback() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        let (newState, effect) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 1))
        #expect(effect == .none)
        #expect(newState.feedbackMessage == "Safari does not support profiles")
        if case let .profiles(browserID, _, _) = newState.mode {
            #expect(browserID == "com.google.Chrome")
        } else {
            Issue.record("Expected to remain in Chrome profiles mode")
        }
    }

    @Test func setDefaultProfilePersists() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        (state, _) = PickerReducer.reduce(state: state, input: .moveDown)
        let (newState, effect) = PickerReducer.reduce(state: state, input: .setDefaultProfile)
        guard case let .persistDefaultProfile(bundleID, directory) = effect else {
            Issue.record("Expected persist")
            return
        }
        #expect(bundleID == "com.google.Chrome")
        #expect(directory == "Profile 1")
        #expect(newState.activeBrowser?.defaultProfileDirectory == "Profile 1")
        #expect(newState.feedbackMessage == "Default set to Work")
        if case let .profiles(_, .loaded(profiles), _) = newState.mode {
            #expect(profiles.first(where: { $0.directoryName == "Profile 1" })?.isDefault == true)
        } else {
            Issue.record("Expected loaded profiles")
        }
    }

    @Test func escapeClearsFilterThenBrowsersThenDismiss() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        (state, _) = PickerReducer.reduce(state: state, input: .typeCharacter("w"))
        (state, _) = PickerReducer.reduce(state: state, input: .escape)
        if case let .profiles(_, _, fq) = state.mode {
            #expect(fq.isEmpty)
        } else {
            Issue.record("Expected profiles mode with empty filter")
        }
        (state, _) = PickerReducer.reduce(state: state, input: .escape)
        #expect(state.mode == .browsers)
        let (_, effect) = PickerReducer.reduce(state: state, input: .escape)
        #expect(effect == .dismiss)
    }

    @Test func permissionRequiredConfirmRequestsAccess() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        let expected = URL(fileURLWithPath: "/tmp/chrome")
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .permissionRequired(expectedDirectoryURL: expected))
        )
        let (_, effect) = PickerReducer.reduce(state: state, input: .confirm)
        guard case let .requestProfilePermission(browser, url) = effect else {
            Issue.record("Expected requestProfilePermission")
            return
        }
        #expect(browser.bundleIdentifier == "com.google.Chrome")
        #expect(url == expected)
    }

    @Test func setDefaultThenEscapeThenDigitTwoUsesUpdatedDefault() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        (state, _) = PickerReducer.reduce(state: state, input: .moveDown)
        (state, _) = PickerReducer.reduce(state: state, input: .setDefaultProfile)
        (state, _) = PickerReducer.reduce(state: state, input: .escape)
        let (_, effect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 2))
        guard case let .launch(browser, profile, _) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(profile == nil)
        #expect(browser.defaultProfileDirectory == "Profile 1")
    }

    @Test func profilesLoadedWithNonMatchingFilterKeepsIndexZero() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(state: state, input: .typeCharacter("z"))
        (state, _) = PickerReducer.reduce(state: state, input: .typeCharacter("z"))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        #expect(state.filteredProfiles.isEmpty)
        #expect(state.selectedProfileIndex == 0)
    }

    @Test func toggleCleanURLStripsTrackersOnLaunchAndCopy() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .toggleCleanURL)
        #expect(state.useCleanedURL == true)
        let (_, launchEffect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 1))
        guard case let .launch(_, _, launchedURL) = launchEffect else {
            Issue.record("Expected launch")
            return
        }
        #expect(launchedURL.absoluteString == "https://example.com/path")

        let (copyState, copyEffect) = PickerReducer.reduce(state: state, input: .copyURL)
        #expect(copyState.feedbackMessage == "Copied clean URL")
        #expect(copyEffect == .copyURL(URL(string: "https://example.com/path")!))
    }

    @Test func copyURLFeedbackAndEffect() {
        let (state, effect) = PickerReducer.reduce(state: initialState(), input: .copyURL)
        #expect(state.feedbackMessage == "Copied URL")
        guard case let .copyURL(url) = effect else {
            Issue.record("Expected copyURL effect")
            return
        }
        #expect(url == TestFixtures.sampleURL)
    }

    @Test func launchBrowserWorksFromProfilesMode() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(chromeProfiles()))
        )
        let (newState, effect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 1))
        guard case let .profiles(browserID, _, _) = newState.mode else {
            Issue.record("Expected profiles mode unchanged")
            return
        }
        #expect(browserID == "com.google.Chrome")
        guard case let .launch(browser, profile, url) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(browser.bundleIdentifier == "com.apple.Safari")
        #expect(profile == nil)
        #expect(url == TestFixtures.sampleURL)
    }

    @Test func moveDownReachesBottomOfLargeProfileList() {
        var profiles: [BrowserProfile] = []
        for index in 0 ..< 15 {
            profiles.append(
                BrowserProfile(
                    directoryName: "Profile \(index)",
                    browserBundleID: "com.google.Chrome",
                    displayName: "User \(index + 1)",
                    isDefault: index == 0
                )
            )
        }

        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .profilesLoaded(browserID: "com.google.Chrome", state: .loaded(profiles))
        )
        #expect(state.selectedProfileIndex == 0)

        for _ in 0 ..< 14 {
            (state, _) = PickerReducer.reduce(state: state, input: .moveDown)
        }
        #expect(state.selectedProfileIndex == 14)

        let (_, effect) = PickerReducer.reduce(state: state, input: .confirm)
        guard case let .launch(_, profile, _) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(profile?.directoryName == "Profile 14")
        #expect(profile?.displayName == "User 15")
    }

    @Test func editingURLUpdatesEffectiveURLAndLaunchesTweakedURL() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .beginEditingURL)
        let tweaked = "https://example.com/tweaked?utm_source=x&fbclid=abc"
        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft(tweaked))
        #expect(state.url?.absoluteString == "https://example.com/tweaked?utm_source=x&fbclid=abc")
        let (_, effect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 1))
        guard case let .launch(_, _, url) = effect else {
            Issue.record("Expected launch")
            return
        }
        #expect(url.absoluteString == "https://example.com/tweaked?utm_source=x&fbclid=abc")
    }

    @Test func invalidURLBlocksLaunchAndFocusesEditor() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .beginEditingURL)
        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft("not a url"))
        let (newState, effect) = PickerReducer.reduce(state: state, input: .launchBrowser(slot: 1))
        #expect(newState.isEditingURL == true)
        #expect(newState.feedbackMessage == "Enter a valid URL first")
        #expect(effect == .focusURLEditor(selectAll: false))
    }

    @Test func cancelURLEditRestoresLastValidURL() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .beginEditingURL)
        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft("https://draft-not-committed.test/path"))
        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft("bad"))
        let (newState, effect) = PickerReducer.reduce(state: state, input: .cancelURLEdit)
        #expect(effect == .endURLEditing)
        #expect(newState.url == TestFixtures.sampleURL)
        #expect(newState.rawURLText == TestFixtures.sampleURL.absoluteString)
        #expect(newState.isEditingURL == false)
    }

    @Test func commitURLEditUpdatesLastValidURLForFutureCancel() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .beginEditingURL)
        (state, _) = PickerReducer.reduce(state: state, input: .updateURLDraft("localhost:3000/api"))
        let (committed, commitEffect) = PickerReducer.reduce(state: state, input: .commitURLEdit)
        #expect(commitEffect == .endURLEditing)
        #expect(committed.url?.absoluteString == "http://localhost:3000/api")
        #expect(committed.rawURLText == "http://localhost:3000/api")
        #expect(committed.isEditingURL == false)

        var next = committed
        (next, _) = PickerReducer.reduce(state: next, input: .beginEditingURL)
        (next, _) = PickerReducer.reduce(state: next, input: .updateURLDraft("broken"))
        let (reverted, cancelEffect) = PickerReducer.reduce(state: next, input: .cancelURLEdit)
        #expect(cancelEffect == .endURLEditing)
        #expect(reverted.url?.absoluteString == "http://localhost:3000/api")
    }

    @Test func cancelURLEditWhenOpenedEmptyDismisses() {
        let state = PickerState(url: nil, browsers: [TestFixtures.safari()], isEditingURL: true)
        let (_, effect) = PickerReducer.reduce(state: state, input: .cancelURLEdit)
        #expect(effect == .dismiss)
    }

    @Test func pasteURLReplacesCurrentURL() {
        var state = initialState()
        let (newState, effect) = PickerReducer.reduce(
            state: state,
            input: .pasteURL("https://clipboard.example/from-board")
        )
        state = newState
        #expect(effect == .endURLEditing)
        #expect(state.url?.host == "clipboard.example")
        #expect(state.rawURLText == "https://clipboard.example/from-board")
        #expect(state.isEditingURL == false)
        #expect(state.feedbackMessage == "Loaded URL from clipboard")
    }

    @Test func openBrowserProfilesWhileEditingValidURLExitsEditMode() {
        var state = initialState()
        (state, _) = PickerReducer.reduce(state: state, input: .beginEditingURL)
        (state, _) = PickerReducer.reduce(
            state: state,
            input: .updateURLDraft("https://example.com/editing")
        )
        #expect(state.isEditingURL == true)
        let (newState, _) = PickerReducer.reduce(state: state, input: .openBrowserProfiles(slot: 2))
        #expect(newState.isEditingURL == false)
        #expect(newState.rawURLText == "https://example.com/editing")
        if case let .profiles(browserID, _, _) = newState.mode {
            #expect(browserID == "com.google.Chrome")
        } else {
            Issue.record("Expected profiles mode")
        }
    }
}
