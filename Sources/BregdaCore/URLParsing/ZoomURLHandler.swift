import Foundation

struct ZoomURLHandler: URLHandler {
    let schemes = ["zoommtg", "zoomus"]

    func transform(_ url: URL, scheme: String) -> URL? {
        guard let source = URLComponents(url: url, resolvingAgainstBaseURL: true),
              source.scheme?.lowercased() == "https",
              source.percentEncodedUser == nil, source.percentEncodedPassword == nil,
              source.rangeOfPort == nil || source.port == 443,
              let host = source.percentEncodedHost?.lowercased(),
              host.wholeMatch(of: #/(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)*zoom\.us/#) != nil,
              let meeting = source.percentEncodedPath.wholeMatch(of: #/\/j\/([0-9]+)/#)
        else { return nil }

        let sourceItems = source.percentEncodedQueryItems ?? []
        // Registration links need the browser's join flow to retain the registrant token.
        guard !sourceItems.contains(where: { $0.name.removingPercentEncoding == "tk" }) else { return nil }
        let passwords = sourceItems.filter { $0.name.removingPercentEncoding == "pwd" }
        guard passwords.count <= 1 else { return nil }

        var target = URLComponents()
        target.scheme = scheme
        target.host = host
        target.path = "/join"
        var queryItems = [
            URLQueryItem(name: "action", value: "join"),
            URLQueryItem(name: "confno", value: String(meeting.1)),
        ]
        // Forward the password's existing escapes, including %2B and %25.
        if let password = passwords.first {
            queryItems.append(URLQueryItem(name: "pwd", value: password.value))
        }
        target.percentEncodedQueryItems = queryItems
        return target.url
    }
}
