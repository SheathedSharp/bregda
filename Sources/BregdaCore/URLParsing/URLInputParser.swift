import Foundation

public struct BregdaSchemePayload: Equatable, Sendable {
    public let targetURL: URL
    public let forcePicker: Bool

    public init(targetURL: URL, forcePicker: Bool) {
        self.targetURL = targetURL
        self.forcePicker = forcePicker
    }
}

public enum URLInputParser {
    private static let allowedSchemes: Set<String> = ["http", "https", "file"]

    /// Unwraps `bregda://` deep links and bookmarklets into their inner target URL.
    /// Supports:
    /// - `bregda://open?url=https%3A%2F%2Fexample.com&choose=1`
    /// - `bregda://choose?url=https%3A%2F%2Fexample.com` (forces picker)
    /// - `bregda://https://example.com/path`
    public static func unwrapBregdaScheme(_ url: URL) -> BregdaSchemePayload? {
        guard url.scheme?.lowercased() == "bregda" else { return nil }

        let raw = url.absoluteString
        if let range = raw.range(of: "://") {
            let afterScheme = String(raw[range.upperBound...])
            let lowerAfter = afterScheme.lowercased()
            if lowerAfter.hasPrefix("https://") || lowerAfter.hasPrefix("http://") || lowerAfter.hasPrefix("file://") {
                guard let parsed = parse(afterScheme) else { return nil }
                return BregdaSchemePayload(targetURL: parsed, forcePicker: false)
            }
        }

        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let action = (components.host ?? "").lowercased()
        let queryItems = components.queryItems ?? []
        guard let urlParam = queryItems.first(where: { $0.name.lowercased() == "url" })?.value,
              let parsed = parse(urlParam)
        else {
            return nil
        }

        let explicitForce = queryItems.contains { item in
            let name = item.name.lowercased()
            guard name == "choose" || name == "picker" || name == "ask" else { return false }
            let val = (item.value ?? "1").lowercased()
            return val != "0" && val != "false" && val != "no"
        }
        let actionForcesPicker = action == "choose" || action == "pick" || action == "picker"

        return BregdaSchemePayload(
            targetURL: parsed,
            forcePicker: explicitForce || actionForcesPicker
        )
    }

    public static func parse(_ raw: String) -> URL? {
        var candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return nil }

        candidate = unwrapWrappingDelimiters(candidate)
        candidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return nil }
        if candidate.contains(where: { $0.isNewline }) { return nil }

        if candidate.contains("://") {
            return parseExplicitScheme(candidate)
        }
        return parseSchemeless(candidate)
    }

    private static func unwrapWrappingDelimiters(_ string: String) -> String {
        guard let first = string.first, let last = string.last, string.count >= 2 else {
            return string
        }

        switch (first, last) {
        case ("<", ">"):
            return String(string.dropFirst().dropLast())
        case ("\"", "\""):
            return String(string.dropFirst().dropLast())
        case ("'", "'"):
            return String(string.dropFirst().dropLast())
        case ("(", ")"):
            if let inner = unwrapOuterBalancedParentheses(string) {
                return inner
            }
            return string
        default:
            return string
        }
    }

    private static func unwrapOuterBalancedParentheses(_ string: String) -> String? {
        guard string.first == "(", string.last == ")" else { return nil }
        let lastIndex = string.index(before: string.endIndex)
        var depth = 0
        var index = string.startIndex
        while index < string.endIndex {
            let character = string[index]
            switch character {
            case "(":
                depth += 1
            case ")":
                depth -= 1
                if depth < 0 {
                    return nil
                }
                if depth == 0, index != lastIndex {
                    return nil
                }
            default:
                break
            }
            index = string.index(after: index)
        }
        guard depth == 0 else { return nil }
        return String(string[string.index(after: string.startIndex)..<lastIndex])
    }

    private static func parseExplicitScheme(_ candidate: String) -> URL? {
        guard let schemeEnd = candidate.range(of: "://") else { return nil }
        let scheme = String(candidate[..<schemeEnd.lowerBound]).lowercased()
        guard allowedSchemes.contains(scheme) else { return nil }

        // Reject whitespace in the authority/host portion of http(s) URLs.
        if scheme == "http" || scheme == "https" {
            let afterScheme = candidate[schemeEnd.upperBound...]
            let authorityEnd = afterScheme.firstIndex(where: { "/?#".contains($0) }) ?? afterScheme.endIndex
            let authority = afterScheme[..<authorityEnd]
            guard !authority.isEmpty, !authority.contains(where: { $0.isWhitespace }) else {
                return nil
            }
        }

        guard let url = makeURL(from: candidate) else { return nil }

        switch scheme {
        case "http", "https":
            guard let host = url.host, !host.isEmpty else { return nil }
            return url
        case "file":
            guard !url.path.isEmpty else { return nil }
            return url
        default:
            return nil
        }
    }

    private static func parseSchemeless(_ candidate: String) -> URL? {
        if candidate.contains(where: { $0.isWhitespace }) {
            return nil
        }
        if hasNonPortSchemePrefix(candidate) {
            return nil
        }

        if isLocalhostCandidate(candidate) || isIPv4HostCandidate(candidate) || isIPv6BracketCandidate(candidate) {
            return parseWithPrependedScheme("http://", to: candidate)
        }

        let hostSegment = hostSegmentWithoutPort(from: candidate)
        if isValidBareDomainHost(hostSegment) {
            return parseWithPrependedScheme("https://", to: candidate)
        }

        return nil
    }

    private static func hasNonPortSchemePrefix(_ candidate: String) -> Bool {
        let authorityEnd = candidate.firstIndex(where: { "/?#".contains($0) }) ?? candidate.endIndex
        let authority = candidate[..<authorityEnd]
        guard !authority.hasPrefix("["), let colon = authority.firstIndex(of: ":") else {
            return false
        }
        let prefix = authority[..<colon]
        guard !prefix.isEmpty, prefix.allSatisfy({ $0.isLetter }) else { return false }

        if String(prefix).lowercased() == "localhost" { return false }

        let afterColon = authority.index(after: colon)
        if afterColon < authority.endIndex, authority[afterColon...].allSatisfy({ $0.isNumber }) {
            return false
        }
        return true
    }

    private static func isLocalhostCandidate(_ candidate: String) -> Bool {
        let lower = candidate.lowercased()
        if lower == "localhost" { return true }
        let prefixes = ["localhost:", "localhost/", "localhost?", "localhost#"]
        return prefixes.contains { lower.hasPrefix($0) }
    }

    private static func isIPv4HostCandidate(_ candidate: String) -> Bool {
        let host = hostSegmentWithoutPort(from: candidate)
        return isValidIPv4(host)
    }

    private static func isIPv6BracketCandidate(_ candidate: String) -> Bool {
        guard candidate.first == "[", let closing = candidate.firstIndex(of: "]") else {
            return false
        }
        let inner = candidate[candidate.index(after: candidate.startIndex)..<closing]
        guard !inner.isEmpty, inner.contains(":") else { return false }
        return inner.allSatisfy { $0.isHexDigit || $0 == ":" || $0 == "." }
    }

    private static func hostSegmentWithoutPort(from candidate: String) -> String {
        var end = candidate.endIndex
        for separator in ["/", "?", "#", ":"] as [Character] {
            if let index = candidate.firstIndex(of: separator), index < end {
                end = index
            }
        }
        return String(candidate[..<end])
    }

    private static func isValidIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), let value = Int(part), (0...255).contains(value) else {
                return false
            }
        }
        return true
    }

    private static func isValidBareDomainHost(_ host: String) -> Bool {
        guard !host.isEmpty else { return false }
        guard !host.hasPrefix("."), !host.hasSuffix("."), !host.contains("..") else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        for label in labels {
            guard !label.isEmpty, !label.hasPrefix("-"), !label.hasSuffix("-") else {
                return false
            }
            guard label.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
                return false
            }
        }
        guard let tld = labels.last, tld.count >= 2, tld.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return false
        }
        return true
    }

    private static func parseWithPrependedScheme(_ scheme: String, to candidate: String) -> URL? {
        guard let url = makeURL(from: scheme + candidate) else { return nil }
        guard let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private static func makeURL(from string: String) -> URL? {
        if let url = URL(string: string) {
            return url
        }
        return URL(string: string, encodingInvalidCharacters: true)
    }
}