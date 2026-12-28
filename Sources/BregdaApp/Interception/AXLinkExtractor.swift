import AppKit
import ApplicationServices
import BregdaCore
import Foundation

public struct AXLinkHit: Equatable, Sendable {
    public let url: URL
    public let pageURL: URL?

    public init(url: URL, pageURL: URL? = nil) {
        self.url = url
        self.pageURL = pageURL
    }
}

@MainActor
public final class AXLinkExtractor {
    private static let axMessagingTimeout: Float = 0.12
    private static let manualAXAttribute = "AXManualAccessibility" as CFString
    private static let allowedSchemes: Set<String> = ["http", "https"]

    private static let editableRoles: Set<String> = [
        "AXTextField",
        "AXSearchField",
        "AXComboBox",
    ]

    private static let containerRolesToIgnoreDirectURL: Set<String> = [
        "AXWebArea",
        "AXWindow",
        "AXApplication",
        "AXScrollArea",
    ]

    private var enabledManualAXPIDs: Set<pid_t> = []

    public init() {}

    public static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    public static func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// Finds the PID owning the topmost visible on-screen window under a Quartz global display point.
    /// Runs in ~0.1ms without any Accessibility IPC so non-matching clicks incur zero AX overhead.
    public static func topmostWindowOwnerPID(at quartzPoint: CGPoint) -> pid_t? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        for info in windowInfoList {
            guard let pidNumber = info[kCGWindowOwnerPID as String] as? Int32 else { continue }
            let pid = pid_t(pidNumber)
            guard pid > 0, pid != ownPID else { continue }

            // Skip invisible windows and high system overlay layers (status bar / Dock / notifications).
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }
            if let layer = info[kCGWindowLayer as String] as? Int, layer != 0 {
                continue
            }
            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.width >= 20,
                  rect.height >= 20,
                  rect.contains(quartzPoint)
            else {
                continue
            }
            return pid
        }

        return nil
    }

    /// Enables Chromium/Electron/CEF lightweight manual accessibility on the given PID once,
    /// allowing `AXLink` and `AXWebArea` queries without activating full VoiceOver mode.
    public func enableManualAccessibilityIfNeeded(for pid: pid_t, bundleIdentifier: String?) {
        guard pid > 0, Self.isAccessibilityTrusted(prompt: false) else { return }
        guard !enabledManualAXPIDs.contains(pid) else { return }
        guard Self.shouldEnableManualAX(bundleIdentifier: bundleIdentifier) else { return }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, Self.axMessagingTimeout)
        AXUIElementSetAttributeValue(appElement, Self.manualAXAttribute, kCFBooleanTrue)
        enabledManualAXPIDs.insert(pid)
    }

    public func pruneTerminatedPIDs() {
        let alive = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        enabledManualAXPIDs = enabledManualAXPIDs.intersection(alive)
    }

    private static func shouldEnableManualAX(bundleIdentifier: String?) -> Bool {
        guard let id = bundleIdentifier else { return false }
        if BrowserSourceClassifier.hostBrowserBundleID(for: id) != nil && id != "com.apple.Safari" {
            return true
        }
        let canonical = KnownInAppBrowserApps.canonicalBundleID(for: id)
        if KnownInAppBrowserApps.all.contains(where: { $0.bundleIdentifier == canonical }) {
            return true
        }
        return false
    }

    /// Inspects the UI element at a Quartz global point in the target app to extract a clicked HTTP(S) URL
    /// and (when inside a web page) the enclosing `AXWebArea` page URL.
    public func extractLink(at quartzPoint: CGPoint, pid: pid_t, bundleIdentifier: String?) -> AXLinkHit? {
        guard Self.isAccessibilityTrusted(prompt: false) else { return nil }

        enableManualAccessibilityIfNeeded(for: pid, bundleIdentifier: bundleIdentifier)

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, Self.axMessagingTimeout)

        var rawHit: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(
            appElement,
            Float(quartzPoint.x),
            Float(quartzPoint.y),
            &rawHit
        )
        guard status == .success, let hitElement = rawHit else { return nil }
        AXUIElementSetMessagingTimeout(hitElement, Self.axMessagingTimeout)

        // Never swallow clicks inside editable text inputs (browser address bar, search fields, chat compose box).
        if isEditableInputElement(hitElement) {
            return nil
        }

        var foundLinkURL: URL?
        var foundPageURL: URL?

        var current: AXUIElement? = hitElement
        var depth = 0
        let maxAncestorDepth = 14

        while let element = current, depth < maxAncestorDepth {
            AXUIElementSetMessagingTimeout(element, Self.axMessagingTimeout)
            let role = stringAttribute(kAXRoleAttribute, of: element)

            if role == "AXWebArea" {
                if foundPageURL == nil {
                    foundPageURL = urlAttribute(kAXURLAttribute, of: element)
                }
                if foundLinkURL != nil {
                    break
                }
            }

            if foundLinkURL == nil {
                if role == "AXLink" {
                    if let url = urlAttribute(kAXURLAttribute, of: element) {
                        foundLinkURL = url
                    } else if let textURL = extractTextURL(from: element, at: quartzPoint, allowLooseMatch: true) {
                        foundLinkURL = textURL
                    }
                } else if let role, !Self.containerRolesToIgnoreDirectURL.contains(role) {
                    if let url = urlAttribute(kAXURLAttribute, of: element) {
                        foundLinkURL = url
                    } else if depth <= 2 {
                        if let attributedURL = extractAttributedLinkURL(from: element, at: quartzPoint) {
                            foundLinkURL = attributedURL
                        } else if let textURL = extractTextURL(from: element, at: quartzPoint, allowLooseMatch: false) {
                            foundLinkURL = textURL
                        }
                    }
                }
            }

            if foundLinkURL != nil && foundPageURL != nil {
                break
            }

            current = elementAttribute(kAXParentAttribute, of: element)
            depth += 1
        }

        guard let clickedURL = foundLinkURL else { return nil }
        return AXLinkHit(url: clickedURL, pageURL: foundPageURL)
    }

    /// Searches a newly created in-app browser window (e.g. WeChat link card WebView) for an `AXWebArea` HTTP(S) URL.
    public func findWebAreaURL(in window: AXUIElement) -> URL? {
        AXUIElementSetMessagingTimeout(window, Self.axMessagingTimeout)

        // Direct window URL (rare, some custom wrappers expose AXDocument/AXURL)
        if let direct = urlAttribute(kAXURLAttribute, of: window) {
            return direct
        }

        var queue: [(element: AXUIElement, depth: Int)] = [(window, 0)]
        var visited = 0
        let maxNodes = 160
        let maxDepth = 10

        while !queue.isEmpty && visited < maxNodes {
            let (node, depth) = queue.removeFirst()
            visited += 1
            AXUIElementSetMessagingTimeout(node, Self.axMessagingTimeout)

            let role = stringAttribute(kAXRoleAttribute, of: node)
            if role == "AXWebArea" {
                if let webURL = urlAttribute(kAXURLAttribute, of: node) {
                    return webURL
                }
            }

            guard depth < maxDepth else { continue }
            for child in children(of: node) {
                queue.append((child, depth + 1))
            }
        }

        return nil
    }

    @discardableResult
    public func closeWindow(_ window: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(window, Self.axMessagingTimeout)
        if let closeButton = elementAttribute(kAXCloseButtonAttribute, of: window) {
            AXUIElementSetMessagingTimeout(closeButton, Self.axMessagingTimeout)
            return AXUIElementPerformAction(closeButton, kAXPressAction as CFString) == .success
        }
        return false
    }

    // MARK: - Element Inspection Helpers

    private func isEditableInputElement(_ element: AXUIElement) -> Bool {
        guard let role = stringAttribute(kAXRoleAttribute, of: element) else { return false }
        if Self.editableRoles.contains(role) {
            return true
        }
        if role == "AXTextArea" {
            var settable: DarwinBoolean = false
            if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success,
               settable.boolValue
            {
                return true
            }
        }
        return false
    }

    private func extractAttributedLinkURL(from element: AXUIElement, at point: CGPoint) -> URL? {
        guard let range = characterRange(at: point, in: element) else { return nil }
        var queryRange = CFRange(location: max(0, range.location), length: max(1, range.length))
        guard let rangeValue = AXValueCreate(.cfRange, &queryRange) else { return nil }

        var rawAttr: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXAttributedStringForRangeParameterizedAttribute as CFString,
            rangeValue,
            &rawAttr
        )
        guard status == .success, let attrString = rawAttr as? NSAttributedString, attrString.length > 0 else {
            return nil
        }

        let attrs = attrString.attributes(at: 0, effectiveRange: nil)
        for key in [NSAttributedString.Key.link, NSAttributedString.Key("AXLink")] {
            if let value = attrs[key] {
                if let url = parseHTTPURL(from: value) {
                    return url
                }
                if CFGetTypeID(value as CFTypeRef) == AXUIElementGetTypeID() {
                    let linkEl = value as! AXUIElement
                    if let url = urlAttribute(kAXURLAttribute, of: linkEl) {
                        return url
                    }
                }
            }
        }
        return nil
    }

    private func extractTextURL(from element: AXUIElement, at point: CGPoint, allowLooseMatch: Bool) -> URL? {
        let charIndex = characterRange(at: point, in: element)?.location

        if let valueText = stringAttribute(kAXValueAttribute, of: element),
           let url = URLTextHitDetector.extractURL(
               in: valueText,
               nearCharacterIndex: charIndex,
               allowLooseMatch: allowLooseMatch
           )
        {
            return url
        }

        for attr in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
            if let text = stringAttribute(attr, of: element),
               let url = URLTextHitDetector.extractURL(
                   in: text,
                   nearCharacterIndex: nil,
                   allowLooseMatch: allowLooseMatch
               )
            {
                return url
            }
        }

        return nil
    }

    private func characterRange(at point: CGPoint, in element: AXUIElement) -> CFRange? {
        var pt = point
        guard let pointValue = AXValueCreate(.cgPoint, &pt) else { return nil }
        var rawRange: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXRangeForPositionParameterizedAttribute as CFString,
            pointValue,
            &rawRange
        )
        guard status == .success,
              let value = rawRange,
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }

        let axVal = value as! AXValue
        guard AXValueGetType(axVal) == .cfRange else { return nil }
        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(axVal, .cfRange, &range) else { return nil }
        return range
    }

    private func stringAttribute(_ name: String, of element: AXUIElement) -> String? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &raw) == .success,
              let str = raw as? String,
              !str.isEmpty
        else { return nil }
        return str
    }

    private func urlAttribute(_ name: String, of element: AXUIElement) -> URL? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &raw) == .success,
              let value = raw
        else { return nil }
        return parseHTTPURL(from: value)
    }

    private func elementAttribute(_ name: String, of element: AXUIElement) -> AXUIElement? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &raw) == .success,
              let value = raw,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &raw) == .success,
              let list = raw as? [AXUIElement]
        else { return [] }
        return list
    }

    private func parseHTTPURL(from value: Any) -> URL? {
        if let url = value as? URL {
            return validateHTTP(url)
        }
        if let nsURL = value as? NSURL {
            return validateHTTP(nsURL as URL)
        }
        if let str = value as? String, let parsed = URLInputParser.parse(str) {
            return validateHTTP(parsed)
        }
        return nil
    }

    private func validateHTTP(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(),
              Self.allowedSchemes.contains(scheme),
              let host = url.host,
              !host.isEmpty
        else { return nil }
        return url
    }
}
