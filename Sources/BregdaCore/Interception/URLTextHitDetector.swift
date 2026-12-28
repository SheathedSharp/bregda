import Foundation

public enum URLTextHitDetector {
    private static let allowedSchemes: Set<String> = ["http", "https"]

    /// Extracts an HTTP(S) URL from Accessibility text around an optional UTF-16 character index.
    /// - When `characterIndex` is provided, matches the URL covering that offset (with ±2 char edge tolerance).
    /// - When `characterIndex` is `nil`, returns a URL only when `allowLooseMatch` is true (e.g. `AXLink`)
    ///   or when the text is predominantly a single URL (avoiding false positives on normal chat paragraphs).
    public static func extractURL(
        in text: String,
        nearCharacterIndex characterIndex: Int? = nil,
        allowLooseMatch: Bool = false
    ) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Direct full-string URL fast path
        if let direct = URLInputParser.parse(trimmed),
           let scheme = direct.scheme?.lowercased(),
           allowedSchemes.contains(scheme)
        {
            return direct
        }

        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let matches = detector.matches(in: text, options: [], range: fullRange).compactMap { match -> (NSRange, URL)? in
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  allowedSchemes.contains(scheme),
                  let host = url.host,
                  !host.isEmpty
            else { return nil }
            return (match.range, url)
        }

        guard !matches.isEmpty else { return nil }

        if let index = characterIndex {
            let tolerance = 2
            for (range, url) in matches {
                let start = max(0, range.location - tolerance)
                let end = range.location + range.length + tolerance
                if index >= start && index <= end {
                    return url
                }
            }
            return nil
        }

        if allowLooseMatch {
            return matches.first?.1
        }

        if matches.count == 1, let only = matches.first {
            // Only accept without cursor index if the text is mostly the URL itself (e.g. a URL-only bubble).
            let trimmedUTF16Len = trimmed.utf16.count
            if trimmedUTF16Len > 0, Double(only.0.length) / Double(trimmedUTF16Len) >= 0.65 {
                return only.1
            }
        }

        return nil
    }
}

public enum HostAffinity {
    private static let compoundPublicSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk",
        "com.cn", "net.cn", "org.cn", "gov.cn", "edu.cn",
        "com.hk", "com.tw", "com.sg", "com.au", "co.jp", "ne.jp", "or.jp", "co.kr",
    ]

    /// Returns a coarse registrable site key (eTLD+1) so subdomains of the same product
    /// (`gist.github.com` and `github.com`) are treated as the same site, while distinct sites
    /// (`github.com` vs `apple.com`, or `a.com.cn` vs `b.com.cn`) are treated as cross-site.
    public static func registrableSite(for url: URL) -> String? {
        guard var host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty
        else { return nil }

        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { return nil }

        if host == "localhost" || isIPAddress(host) {
            return host
        }

        let labels = host.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return host }

        let lastTwo = "\(labels[labels.count - 2]).\(labels[labels.count - 1])"
        if labels.count >= 3, compoundPublicSuffixes.contains(lastTwo) {
            return "\(labels[labels.count - 3]).\(lastTwo)"
        }
        return lastTwo
    }

    public static func isSameSite(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let leftSite = registrableSite(for: lhs),
              let rightSite = registrableSite(for: rhs)
        else { return false }
        return leftSite == rightSite
    }

    private static func isIPAddress(_ host: String) -> Bool {
        if host.contains(":") { return true }
        let parts = host.split(separator: ".")
        return parts.count == 4 && parts.allSatisfy { $0.allSatisfy(\.isNumber) }
    }
}
