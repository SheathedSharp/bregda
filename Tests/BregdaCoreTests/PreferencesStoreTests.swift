import Carbon.HIToolbox
import Foundation
import Testing
@testable import BregdaCore

@Suite struct PreferencesStoreTests {
    @Test func roundTripPersistence() {
        let suite = UserDefaults(suiteName: UUID().uuidString)!
        let store = PreferencesStore(userDefaults: suite)

        store.browserOrder = ["com.google.Chrome", "com.apple.Safari"]
        store.hiddenBundleIDs = ["com.brave.Browser"]
        store.enabledExtraBundleIDs = ["com.example.app"]
        store.stripTrackingParamsByDefault = true
        store.setDefaultProfileDirectory("Profile 1", for: "com.google.Chrome")
        store.setFolderBookmark(Data([0x01, 0x02]), for: "com.google.Chrome")

        let reload = PreferencesStore(userDefaults: suite)
        #expect(reload.browserOrder == ["com.google.Chrome", "com.apple.Safari"])
        #expect(reload.hiddenBundleIDs == ["com.brave.Browser"])
        #expect(reload.enabledExtraBundleIDs == ["com.example.app"])
        #expect(reload.stripTrackingParamsByDefault == true)
        #expect(reload.defaultProfileDirectory(for: "com.google.Chrome") == "Profile 1")
        #expect(reload.folderBookmark(for: "com.google.Chrome") == Data([0x01, 0x02]))
    }

    @Test func openPickerShortcutDefaultsAndPersistence() {
        let suite = UserDefaults(suiteName: UUID().uuidString)!
        let store = PreferencesStore(userDefaults: suite)

        #expect(store.openPickerShortcutPreference == nil)
        #expect(store.effectiveOpenPickerShortcut == .defaultOpenPicker)

        let custom = GlobalShortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: [.command])
        store.openPickerShortcutPreference = .shortcut(custom)
        #expect(store.effectiveOpenPickerShortcut == custom)

        store.openPickerShortcutPreference = .disabled
        #expect(store.effectiveOpenPickerShortcut == nil)

        store.openPickerShortcutPreference = nil
        #expect(store.effectiveOpenPickerShortcut == .defaultOpenPicker)
    }

    @Test func routingAndMotionPreferencesDefaultsAndRoundTrip() {
        let suite = UserDefaults(suiteName: UUID().uuidString)!
        let store = PreferencesStore(userDefaults: suite)

        #expect(store.inBrowserLinkBehavior == .returnToSourceBrowser)
        #expect(store.routingRules.isEmpty)
        #expect(store.captureActiveBrowserTabOnShortcut == true)
        #expect(store.motionStyle == .expressive)
        #expect(store.showWarpHUDOnAutoRoute == true)

        let rule = RoutingRule(
            sourceAppBundleID: "com.tencent.xinWeChat",
            sourceAppName: "WeChat",
            domainPattern: "github.com",
            action: .openInBrowser(bundleID: "com.google.Chrome", profileDirectory: "Profile 1")
        )
        store.inBrowserLinkBehavior = .preferOtherBrowser
        store.routingRules = [rule]
        store.captureActiveBrowserTabOnShortcut = false
        store.motionStyle = .subtle
        store.showWarpHUDOnAutoRoute = false

        let reloaded = PreferencesStore(userDefaults: suite)
        #expect(reloaded.inBrowserLinkBehavior == .preferOtherBrowser)
        #expect(reloaded.routingRules == [rule])
        #expect(reloaded.captureActiveBrowserTabOnShortcut == false)
        #expect(reloaded.motionStyle == .subtle)
        #expect(reloaded.showWarpHUDOnAutoRoute == false)
    }

    @Test func clickInterceptPreferencesDefaultDisabledAndRoundTrip() {
        let suite = UserDefaults(suiteName: UUID().uuidString)!
        let store = PreferencesStore(userDefaults: suite)

        #expect(store.clickInterceptPreferences.isEnabled == false)
        #expect(store.clickInterceptPreferences.modifierTrigger == .option)
        #expect(store.clickInterceptPreferences.alwaysInterceptBundleIDs.contains("com.tencent.xinWeChat"))

        var updated = store.clickInterceptPreferences
        updated.isEnabled = true
        updated.modifierTrigger = .commandOption
        updated.interceptBrowserCrossSiteLinks = true
        updated.handoffInAppBrowserWindows = false
        updated.alwaysInterceptBundleIDs.insert("com.custom.chat")
        store.clickInterceptPreferences = updated

        let reloaded = PreferencesStore(userDefaults: suite)
        #expect(reloaded.clickInterceptPreferences == updated)
    }
}