import Foundation

struct TelegramURLHandler: URLHandler {
    let schemes = ["tg"]

    // Telegram uses the same path prefix for usernames and actions such as /login/<code>.
    // https://core.telegram.org/api/links
    private static let reservedPaths: Set<String> = [
        "a", "addemoji", "addlist", "addstickers", "addstyle", "addtheme", "auction", "auth",
        "bg", "boost", "botinvite", "c", "call", "confirmphone", "contact", "giftcode", "invoice",
        "iv", "joinchat", "k", "login", "m", "msg", "newbot", "nft", "oauth", "proxy", "s",
        "setlanguage", "settings", "share", "socks", "web", "z",
    ]

    func transform(_ url: URL, scheme: String) -> URL? {
        guard let source = URLComponents(url: url, resolvingAgainstBaseURL: true),
              source.scheme?.lowercased() == "https",
              source.percentEncodedUser == nil, source.percentEncodedPassword == nil,
              source.rangeOfPort == nil || source.port == 443,
              let host = source.percentEncodedHost?.lowercased(),
              host == "t.me" || host == "telegram.me" || host == "telegram.dog"
        else { return nil }

        var path = source.percentEncodedPath
            .split(separator: "/", omittingEmptySubsequences: false)
            .map(String.init).dropFirst()
        if path.last == "" { path.removeLast() }
        guard let name = path.popFirst() else { return nil }

        var target = URLComponents()
        target.scheme = scheme
        var items: [URLQueryItem]
        if name == "c" {
            guard let channel = path.popFirst(), Self.isID(channel), !path.isEmpty else { return nil }
            target.host = "privatepost"
            items = [URLQueryItem(name: "channel", value: channel)]
        } else {
            guard name.wholeMatch(of: #/[a-zA-Z][a-zA-Z0-9_]{0,31}/#) != nil,
                  !name.hasSuffix("_"), !name.contains("__"), !Self.reservedPaths.contains(name.lowercased())
            else { return nil }
            target.host = "resolve"
            items = [URLQueryItem(name: "domain", value: name)]
        }

        // Both public and private messages end in /<post> or /<thread>/<post>.
        guard path.count <= 2, path.allSatisfy(Self.isID) else { return nil }
        if let post = path.last {
            items.append(URLQueryItem(name: "post", value: post))
            if path.count == 2, let thread = path.first {
                items.append(URLQueryItem(name: "thread", value: thread))
            }
        }

        for item in source.percentEncodedQueryItems ?? [] {
            guard !items.contains(where: { $0.name == item.name }) else { return nil }
            switch item.name {
            case "profile" where path.isEmpty && item.value == nil,
                 "single" where !path.isEmpty && item.value == nil:
                break
            case "thread", "comment":
                guard !path.isEmpty, let value = item.value, Self.isID(value) else { return nil }
            default:
                return nil
            }
            items.append(item)
        }
        target.queryItems = items
        return target.url
    }

    private static func isID(_ value: String) -> Bool {
        value.wholeMatch(of: #/[1-9][0-9]*/#) != nil && Int64(value) != nil
    }
}
