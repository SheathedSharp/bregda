import AppKit
import BregdaCore
import Carbon.HIToolbox
import Foundation

@MainActor
public final class SourceAppResolver {
    private var observer: NSObjectProtocol?
    private var lastExternalApp: NSRunningApplication?
    private var lastExternalActivatedAt: Date?

    private static let ignoredSystemBundleIDs: Set<String> = [
        "com.apple.loginwindow",
        "com.apple.dock",
        "com.apple.coreservices.uiagent",
        "com.apple.Spotlight",
    ]

    public init() {
        if let front = NSWorkspace.shared.frontmostApplication, !Self.isSelf(front) {
            lastExternalApp = front
            lastExternalActivatedAt = Date()
        }

        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            MainActor.assumeIsolated {
                guard let self, !Self.isSelf(app) else { return }
                self.lastExternalApp = app
                self.lastExternalActivatedAt = Date()
            }
        }
    }

    public func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }

    /// Identifies the external app that triggered an incoming `application(_:open:)` URL event.
    /// Prefers the AppleEvent sender PID when it points to a GUI app, then falls back to the
    /// currently frontmost non-Bregda app (or a very recently active app during cold launch).
    public func resolveIncomingSource(origin: LinkOrigin = .externalClick) -> LinkSourceContext {
        if let senderApp = resolveAppleEventSenderApp() {
            return LinkSourceContext(
                bundleIdentifier: senderApp.bundleIdentifier,
                appName: senderApp.localizedName,
                origin: origin
            )
        }

        if let front = NSWorkspace.shared.frontmostApplication,
           !Self.isSelf(front),
           !Self.isIgnoredSystemApp(front)
        {
            return LinkSourceContext(
                bundleIdentifier: front.bundleIdentifier,
                appName: front.localizedName,
                origin: origin
            )
        }

        if let recent = lastExternalApp,
           let ts = lastExternalActivatedAt,
           Date().timeIntervalSince(ts) < 2.0,
           !recent.isTerminated,
           !Self.isIgnoredSystemApp(recent)
        {
            return LinkSourceContext(
                bundleIdentifier: recent.bundleIdentifier,
                appName: recent.localizedName,
                origin: origin
            )
        }

        return LinkSourceContext(origin: origin)
    }

    /// Returns the currently frontmost external app (used before Bregda activates via global shortcut or menu bar).
    public func frontmostExternalApp() -> NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication, !Self.isSelf(front) {
            return front
        }
        if let recent = lastExternalApp, !recent.isTerminated {
            return recent
        }
        return nil
    }

    private func resolveAppleEventSenderApp() -> NSRunningApplication? {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return nil }
        guard let pidDescriptor = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr)) else {
            return nil
        }
        let pid = pid_t(pidDescriptor.int32Value)
        guard pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        guard let app = NSRunningApplication(processIdentifier: pid),
              !Self.isSelf(app),
              !Self.isIgnoredSystemApp(app)
        else { return nil }
        return app
    }

    private static func isSelf(_ app: NSRunningApplication) -> Bool {
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            return true
        }
        if let id = app.bundleIdentifier {
            return id == Bundle.main.bundleIdentifier || id == KnownBrowsers.bregdaOwnBundleID
        }
        return false
    }

    private static func isIgnoredSystemApp(_ app: NSRunningApplication) -> Bool {
        guard let id = app.bundleIdentifier else { return false }
        return ignoredSystemBundleIDs.contains(id)
    }
}
