import Foundation

protocol URLHandler: Sendable {
    /// Native schemes in order of preference.
    var schemes: [String] { get }

    /// Return nil for links that should stay in the browser.
    func transform(_ url: URL, scheme: String) -> URL?
}

struct URLHandlerRegistry: Sendable {
    static let builtIn = URLHandlerRegistry(handlers: [
        ZoomURLHandler(),
        TelegramURLHandler(),
    ])

    let handlers: [any URLHandler]

    func registeredSchemes(using urlsForApplications: (URL) -> [URL]) -> [URL: Set<String>] {
        var registrations: [URL: Set<String>] = [:]
        for scheme in Set(handlers.flatMap(\.schemes)) {
            guard let probe = URL(string: "\(scheme)://") else { continue }
            for appURL in urlsForApplications(probe) {
                registrations[appURL, default: []].insert(scheme)
            }
        }
        return registrations
    }

    func transform(_ url: URL, for registeredSchemes: Set<String>) -> URL? {
        for handler in handlers {
            for scheme in handler.schemes where registeredSchemes.contains(scheme) {
                if let target = handler.transform(url, scheme: scheme), target.scheme == scheme {
                    return target
                }
            }
        }
        return nil
    }
}
