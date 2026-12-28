import Foundation

public enum LaunchStrategy: Equatable, Sendable {
    case workspaceOpenURL(appURL: URL, url: URL)
    case workspaceOpenApplication(appURL: URL, arguments: [String], createsNewInstance: Bool)
    case directExecutable(executableURL: URL, arguments: [String], activateBundleID: String)
}

public enum BrowserLaunchPlan {
    public static func build(
        browser: BrowserApp,
        explicitProfile: BrowserProfile?,
        url: URL,
        isBrowserAlreadyRunning: Bool,
        executableURL: URL?
    ) -> LaunchStrategy {
        build(
            browser: browser,
            explicitProfileDirectory: explicitProfile?.directoryName,
            url: url,
            isBrowserAlreadyRunning: isBrowserAlreadyRunning,
            executableURL: executableURL
        )
    }

    public static func build(
        browser: BrowserApp,
        explicitProfileDirectory: String?,
        url: URL,
        isBrowserAlreadyRunning: Bool,
        executableURL: URL?
    ) -> LaunchStrategy {
        let trimmedExplicit = explicitProfileDirectory?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveExplicit = trimmedExplicit?.isEmpty == true ? nil : trimmedExplicit
        let targetProfileDir = effectiveExplicit ?? browser.defaultProfileDirectory

        if !browser.supportsProfiles || targetProfileDir == nil {
            return .workspaceOpenURL(appURL: browser.appURL, url: url)
        }

        let arguments = ["--profile-directory=\(targetProfileDir!)", url.absoluteString]

        if isBrowserAlreadyRunning, let execURL = executableURL {
            return .directExecutable(
                executableURL: execURL,
                arguments: arguments,
                activateBundleID: browser.bundleIdentifier
            )
        }

        return .workspaceOpenApplication(
            appURL: browser.appURL,
            arguments: arguments,
            createsNewInstance: isBrowserAlreadyRunning
        )
    }
}