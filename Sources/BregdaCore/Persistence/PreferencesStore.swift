import Foundation

public final class PreferencesStore: @unchecked Sendable {
    private let userDefaults: UserDefaults
    private let lock = NSLock()

    private enum Keys {
        static let browserOrder = "browserOrder"
        static let hiddenBundleIDs = "hiddenBundleIDs"
        static let enabledExtraBundleIDs = "enabledExtraBundleIDs"
        static let defaultProfilePrefix = "defaultProfile."
        static let folderBookmarkPrefix = "folderBookmark."
        static let stripTrackingParamsByDefault = "stripTrackingParamsByDefault"
        static let openPickerShortcutPreference = "openPickerShortcutPreference"
        static let inBrowserLinkBehavior = "inBrowserLinkBehavior"
        static let routingRules = "routingRules"
        static let captureActiveBrowserTabOnShortcut = "captureActiveBrowserTabOnShortcut"
        static let motionStyle = "motionStyle"
        static let showWarpHUDOnAutoRoute = "showWarpHUDOnAutoRoute"
        static let clickInterceptPreferences = "clickInterceptPreferences"
    }

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    public var browserOrder: [String] {
        get { synchronized { userDefaults.stringArray(forKey: Keys.browserOrder) ?? [] } }
        set { synchronized { userDefaults.set(newValue, forKey: Keys.browserOrder) } }
    }

    public var hiddenBundleIDs: Set<String> {
        get {
            synchronized {
                Set(userDefaults.stringArray(forKey: Keys.hiddenBundleIDs) ?? [])
            }
        }
        set { synchronized { userDefaults.set(Array(newValue), forKey: Keys.hiddenBundleIDs) } }
    }

    public var enabledExtraBundleIDs: Set<String> {
        get {
            synchronized {
                Set(userDefaults.stringArray(forKey: Keys.enabledExtraBundleIDs) ?? [])
            }
        }
        set { synchronized { userDefaults.set(Array(newValue), forKey: Keys.enabledExtraBundleIDs) } }
    }

    public var stripTrackingParamsByDefault: Bool {
        get { synchronized { userDefaults.bool(forKey: Keys.stripTrackingParamsByDefault) } }
        set { synchronized { userDefaults.set(newValue, forKey: Keys.stripTrackingParamsByDefault) } }
    }

    public var inBrowserLinkBehavior: InBrowserLinkBehavior {
        get {
            synchronized {
                guard let raw = userDefaults.string(forKey: Keys.inBrowserLinkBehavior),
                      let parsed = InBrowserLinkBehavior(rawValue: raw)
                else {
                    return .returnToSourceBrowser
                }
                return parsed
            }
        }
        set {
            synchronized {
                userDefaults.set(newValue.rawValue, forKey: Keys.inBrowserLinkBehavior)
            }
        }
    }

    public var routingRules: [RoutingRule] {
        get {
            synchronized {
                guard let data = userDefaults.data(forKey: Keys.routingRules) else {
                    return []
                }
                return (try? JSONDecoder().decode([RoutingRule].self, from: data)) ?? []
            }
        }
        set {
            synchronized {
                guard let data = try? JSONEncoder().encode(newValue) else { return }
                userDefaults.set(data, forKey: Keys.routingRules)
            }
        }
    }

    public var captureActiveBrowserTabOnShortcut: Bool {
        get {
            synchronized {
                guard userDefaults.object(forKey: Keys.captureActiveBrowserTabOnShortcut) != nil else {
                    return true
                }
                return userDefaults.bool(forKey: Keys.captureActiveBrowserTabOnShortcut)
            }
        }
        set {
            synchronized {
                userDefaults.set(newValue, forKey: Keys.captureActiveBrowserTabOnShortcut)
            }
        }
    }

    public var motionStyle: MotionStyle {
        get {
            synchronized {
                guard let raw = userDefaults.string(forKey: Keys.motionStyle),
                      let parsed = MotionStyle(rawValue: raw)
                else {
                    return .expressive
                }
                return parsed
            }
        }
        set {
            synchronized {
                userDefaults.set(newValue.rawValue, forKey: Keys.motionStyle)
            }
        }
    }

    public var showWarpHUDOnAutoRoute: Bool {
        get {
            synchronized {
                guard userDefaults.object(forKey: Keys.showWarpHUDOnAutoRoute) != nil else {
                    return true
                }
                return userDefaults.bool(forKey: Keys.showWarpHUDOnAutoRoute)
            }
        }
        set {
            synchronized {
                userDefaults.set(newValue, forKey: Keys.showWarpHUDOnAutoRoute)
            }
        }
    }

    public var clickInterceptPreferences: ClickInterceptPreferences {
        get {
            synchronized {
                guard let data = userDefaults.data(forKey: Keys.clickInterceptPreferences),
                      let decoded = try? JSONDecoder().decode(ClickInterceptPreferences.self, from: data)
                else {
                    return ClickInterceptPreferences()
                }
                return decoded
            }
        }
        set {
            synchronized {
                guard let data = try? JSONEncoder().encode(newValue) else { return }
                userDefaults.set(data, forKey: Keys.clickInterceptPreferences)
            }
        }
    }

    public var openPickerShortcutPreference: GlobalShortcutPreference? {
        get {
            synchronized {
                guard let data = userDefaults.data(forKey: Keys.openPickerShortcutPreference) else {
                    return nil
                }
                return try? JSONDecoder().decode(GlobalShortcutPreference.self, from: data)
            }
        }
        set {
            synchronized {
                let key = Keys.openPickerShortcutPreference
                guard let newValue else {
                    userDefaults.removeObject(forKey: key)
                    return
                }
                guard let data = try? JSONEncoder().encode(newValue) else { return }
                userDefaults.set(data, forKey: key)
            }
        }
    }

    public var effectiveOpenPickerShortcut: GlobalShortcut? {
        switch openPickerShortcutPreference {
        case nil:
            return .defaultOpenPicker
        case .disabled:
            return nil
        case .shortcut(let shortcut):
            return shortcut
        }
    }

    public func defaultProfileDirectory(for bundleID: String) -> String? {
        synchronized {
            userDefaults.string(forKey: Keys.defaultProfilePrefix + bundleID)
        }
    }

    public func setDefaultProfileDirectory(_ dir: String?, for bundleID: String) {
        synchronized {
            let key = Keys.defaultProfilePrefix + bundleID
            if let dir {
                userDefaults.set(dir, forKey: key)
            } else {
                userDefaults.removeObject(forKey: key)
            }
        }
    }

    public func folderBookmark(for bundleID: String) -> Data? {
        synchronized {
            userDefaults.data(forKey: Keys.folderBookmarkPrefix + bundleID)
        }
    }

    public func setFolderBookmark(_ data: Data?, for bundleID: String) {
        synchronized {
            let key = Keys.folderBookmarkPrefix + bundleID
            if let data {
                userDefaults.set(data, forKey: key)
            } else {
                userDefaults.removeObject(forKey: key)
            }
        }
    }

    private func synchronized<T>(_ work: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }
}