import AppKit
import ApplicationServices
import BregdaCore
import Foundation

public enum ActiveBrowserTabReader {
    private enum ScriptDialect {
        case safari
        case chromium
    }

    private static let supportedDialects: [String: ScriptDialect] = [
        "com.apple.Safari": .safari,
        "com.apple.SafariTechnologyPreview": .safari,
        "com.kagi.kagimacOS": .safari,
        "com.google.Chrome": .chromium,
        "com.google.Chrome.canary": .chromium,
        "com.google.Chrome.beta": .chromium,
        "company.thebrowser.Browser": .chromium,
        "com.brave.Browser": .chromium,
        "com.microsoft.edgemac": .chromium,
        "com.vivaldi.Vivaldi": .chromium,
        "com.operasoftware.Opera": .chromium,
        "org.chromium.Chromium": .chromium,
    ]

    public static func isSupported(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return supportedDialects[bundleIdentifier] != nil
    }

    /// Reads the active tab URL from a running scriptable browser without blocking the main actor.
    /// Automatically respects macOS Automation permission: if previously denied, returns `nil` immediately.
    public static func fetchActiveTabURL(for bundleIdentifier: String) async -> URL? {
        guard let dialect = supportedDialects[bundleIdentifier] else { return nil }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = readActiveTabSync(bundleIdentifier: bundleIdentifier, dialect: dialect)
                continuation.resume(returning: result)
            }
        }
    }

    private static func readActiveTabSync(bundleIdentifier: String, dialect: ScriptDialect) -> URL? {
        guard let targetDescriptor = NSAppleEventDescriptor(bundleIdentifier: bundleIdentifier).aeDesc else {
            return nil
        }

        let permissionStatus = AEDeterminePermissionToAutomateTarget(
            targetDescriptor,
            AEEventClass(typeWildCard),
            AEEventID(typeWildCard),
            true
        )
        guard permissionStatus == noErr else {
            return nil
        }

        let escapedBundleID = bundleIdentifier.replacingOccurrences(of: "\"", with: "\\\"")
        let source: String
        switch dialect {
        case .safari:
            source = """
            tell application id "\(escapedBundleID)"
                if (count of windows) > 0 then
                    return URL of current tab of front window
                end if
            end tell
            """
        case .chromium:
            source = """
            tell application id "\(escapedBundleID)"
                if (count of windows) > 0 then
                    return URL of active tab of front window
                end if
            end tell
            """
        }

        guard let script = NSAppleScript(source: source) else { return nil }
        var errorDict: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorDict)
        guard errorDict == nil, let raw = descriptor.stringValue else {
            return nil
        }
        return URLInputParser.parse(raw)
    }
}
