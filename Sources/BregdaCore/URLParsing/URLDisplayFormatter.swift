import Foundation

public struct FormattedURL: Equatable, Sendable {
    public let scheme: String
    public let host: String
    public let displayHost: String
    public let displayPath: String
    public let cleanDisplayPath: String
    public let isSecure: Bool
    public let trackingParameterCount: Int
    public let cleanedURL: URL
}

public enum URLDisplayFormatter {
    private static let trackingKeys: Set<String> = [
        "fbclid", "gclid", "mc_cid", "mc_eid", "spm", "vd_source", "si", "igshid",
    ]

    private static func isTrackingKey(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.hasPrefix("utm_") { return true }
        return trackingKeys.contains(lower)
    }

    private static func formatHTTPPath(url: URL, stripTracking: Bool) -> String {
        var result = ""
        let decodedPath = url.path.removingPercentEncoding ?? url.path
        if decodedPath != "/" && !decodedPath.isEmpty {
            result = decodedPath
        }
        if let query = url.query, !query.isEmpty {
            let pairs = query.split(separator: "&").filter { pair in
                guard stripTracking else { return true }
                let name = pair.split(separator: "=", maxSplits: 1).first.map(String.init) ?? ""
                return !isTrackingKey(name)
            }
            if !pairs.isEmpty {
                let joined = pairs.joined(separator: "&")
                let decodedQuery = joined.removingPercentEncoding ?? joined
                if result.isEmpty { result = "/" }
                result += "?" + decodedQuery
            }
        }
        return result
    }

    public static func format(_ url: URL) -> FormattedURL {
        let scheme = url.scheme ?? ""
        let isSecure = scheme.lowercased() == "https"
        let isHTTP = scheme.lowercased() == "http" || isSecure

        let host: String
        let displayHost: String
        if url.isFileURL {
            host = url.lastPathComponent
            displayHost = host
        } else if isHTTP {
            host = url.host ?? ""
            if host.lowercased().hasPrefix("www.") {
                displayHost = String(host.dropFirst(4))
            } else {
                displayHost = host
            }
        } else {
            host = url.host ?? ""
            displayHost = host
        }

        var trackingCount = 0
        var cleaned = url

        if isHTTP, var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = components.queryItems, !items.isEmpty
        {
            var kept: [URLQueryItem] = []
            for item in items {
                if isTrackingKey(item.name) {
                    trackingCount += 1
                } else {
                    kept.append(item)
                }
            }
            if trackingCount > 0 {
                components.queryItems = kept.isEmpty ? nil : kept
                if let newURL = components.url {
                    cleaned = newURL
                }
            }
        }

        let displayPath: String
        let cleanDisplayPath: String
        if isHTTP {
            displayPath = formatHTTPPath(url: url, stripTracking: false)
            cleanDisplayPath = formatHTTPPath(url: url, stripTracking: true)
        } else {
            let path = url.path.removingPercentEncoding ?? url.path
            displayPath = path
            cleanDisplayPath = path
        }

        return FormattedURL(
            scheme: scheme,
            host: host,
            displayHost: displayHost,
            displayPath: displayPath,
            cleanDisplayPath: cleanDisplayPath,
            isSecure: isSecure,
            trackingParameterCount: trackingCount,
            cleanedURL: cleaned
        )
    }
}