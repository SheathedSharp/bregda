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