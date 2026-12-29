import AppKit
import Foundation

public enum BrowserLauncherError: Error, Sendable {
    case launchFailed(String)
    case unsupportedURL
}

public final class BrowserLauncher: @unchecked Sendable {
    public init() {}

    public func launch(browser: BrowserApp, profile: BrowserProfile?, url: URL) throws {
        try launch(browser: browser, profileDirectory: profile?.directoryName, url: url)
    }

    public func launch(browser: BrowserApp, profileDirectory: String?, url: URL) throws {
        let isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleIdentifier).isEmpty
        let executableURL = Bundle(url: browser.appURL)?.executableURL
        let strategy = BrowserLaunchPlan.build(
            browser: browser,
            explicitProfileDirectory: profileDirectory,
            url: url,
            isBrowserAlreadyRunning: isRunning,
            executableURL: executableURL
        )
        try execute(strategy, fallbackAppURL: browser.appURL)
    }

    private func execute(_ strategy: LaunchStrategy, fallbackAppURL: URL) throws {
        switch strategy {
        case .unsupportedURL:
            throw BrowserLauncherError.unsupportedURL

        case let .workspaceOpenURL(appURL, url):
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open(
                [url],
                withApplicationAt: appURL,
                configuration: config
            ) { _, error in
                if let error {
                    NSLog("Bregda launch error: %@", error.localizedDescription)
                }
            }

        case let .workspaceOpenApplication(appURL, arguments, createsNewInstance):
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.arguments = arguments
            config.createsNewApplicationInstance = createsNewInstance
            NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, error in
                if let error {
                    NSLog("Bregda launch error: %@", error.localizedDescription)
                }
            }

        case let .directExecutable(executableURL, arguments, activateBundleID):
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    DispatchQueue.main.async {
                        NSRunningApplication
                            .runningApplications(withBundleIdentifier: activateBundleID)
                            .first?
                            .activate()
                    }
                } else {
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    config.arguments = arguments
                    config.createsNewApplicationInstance = true
                    NSWorkspace.shared.openApplication(at: fallbackAppURL, configuration: config) { _, error in
                        if let error {
                            NSLog("Bregda fallback launch error: %@", error.localizedDescription)
                        }
                    }
                }
            }
            try process.run()
        }
    }
}
