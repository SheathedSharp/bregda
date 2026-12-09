import Foundation

public final class ProfileRepository: @unchecked Sendable {
    private let preferences: PreferencesStore
    private let fileManager: FileManager

    public init(preferences: PreferencesStore, fileManager: FileManager = .default) {
        self.preferences = preferences
        self.fileManager = fileManager
    }

    public func expectedDirectoryURL(for browser: BrowserApp) -> URL? {
        guard let subpath = browser.chromiumDataSubpath else { return nil }
        return fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
            .appendingPathComponent(subpath)
    }

    private func readDirectoryURL(for browser: BrowserApp, expected: URL, read: (URL) throws -> ProfileLoadState) -> ProfileLoadState {
        if let bookmark = preferences.folderBookmark(for: browser.bundleIdentifier) {
            var isStale = false
            let resolved: URL? = (try? URL(
                resolvingBookmarkData: bookmark,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )) ?? (try? URL(
                resolvingBookmarkData: bookmark,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ))

            if let resolved {
                let accessed = resolved.startAccessingSecurityScopedResource()
                defer {
                    if accessed { resolved.stopAccessingSecurityScopedResource() }
                }
                if isStale {
                    try? saveGrantedDirectory(resolved, for: browser.bundleIdentifier)
                }
                do {
                    return try read(resolved)
                } catch {
                    // Fall through to expected directory if bookmark target became unusable.
                    if resolved.standardizedFileURL == expected.standardizedFileURL {
                        return mapReadError(error, expected: expected)
                    }
                }
            }
        }

        do {
            return try read(expected)
        } catch {
            return mapReadError(error, expected: expected)
        }
    }

    private func mapReadError(_ error: Error, expected: URL) -> ProfileLoadState {
        if Self.isPermissionError(error) {
            return .permissionRequired(expectedDirectoryURL: expected)
        }
        if Self.isNotFoundError(error) {
            return .notFound(expectedDirectoryURL: expected)
        }
        return .failed(error.localizedDescription)
    }

    public static func isPermissionError(_ error: Error) -> Bool {
        func check(_ ns: NSError) -> Bool {
            if ns.domain == NSCocoaErrorDomain, ns.code == CocoaError.fileReadNoPermission.rawValue {
                return true
            }
            if ns.domain == NSPOSIXErrorDomain, ns.code == Int(EPERM) || ns.code == Int(EACCES) {
                return true
            }
            if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
                return check(underlying)
            }
            return false
        }
        return check(error as NSError)
    }

    public static func isNotFoundError(_ error: Error) -> Bool {
        func check(_ ns: NSError) -> Bool {
            if ns.domain == NSCocoaErrorDomain, ns.code == CocoaError.fileReadNoSuchFile.rawValue {
                return true
            }
            if ns.domain == NSPOSIXErrorDomain, ns.code == Int(ENOENT) {
                return true
            }
            if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
                return check(underlying)
            }
            return false
        }
        return check(error as NSError)
    }

    public func loadProfiles(for browser: BrowserApp) -> ProfileLoadState {
        if !browser.supportsProfiles || browser.chromiumDataSubpath == nil {
            return .notSupported
        }
        guard let expectedDir = expectedDirectoryURL(for: browser) else {
            return .notSupported
        }

        return readDirectoryURL(for: browser, expected: expectedDir) { dir in
            let localStateURL = dir.appendingPathComponent("Local State")
            let data = try Data(contentsOf: localStateURL)
            let pinned = preferences.defaultProfileDirectory(for: browser.bundleIdentifier)
            do {
                let profiles = try ChromiumLocalStateParser.parse(
                    data: data,
                    browserBundleID: browser.bundleIdentifier,
                    baseDirectoryURL: dir,
                    pinnedDefaultDirectory: pinned
                )
                return .loaded(profiles)
            } catch let error as ChromiumLocalStateParserError {
                return .failed(String(describing: error))
            }
        }
    }

    public func saveGrantedDirectory(_ url: URL, for bundleID: String) throws {
        let directoryURL: URL
        if url.lastPathComponent == "Local State" {
            directoryURL = url.deletingLastPathComponent()
        } else {
            directoryURL = url
        }

        let data: Data
        if let scoped = try? directoryURL.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            data = scoped
        } else {
            data = try directoryURL.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }
        preferences.setFolderBookmark(data, for: bundleID)
    }
}