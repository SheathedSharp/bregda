import Foundation
import Testing
@testable import BregdaCore

@Suite struct URLHandlerRegistryTests {
    @Test func oneAppCanHandleLinksFromDifferentServices() throws {
        let registry = URLHandlerRegistry.builtIn
        let app = TestFixtures.appURL("Multi-purpose App")
        let chatOnly = TestFixtures.appURL("Chat")
        let registrations = registry.registeredSchemes { url in
            switch url.scheme {
            case "zoomus": [app]
            case "tg": [app, chatOnly]
            default: []
            }
        }

        let schemes = try #require(registrations[app])
        #expect(schemes == ["zoomus", "tg"])
        let chat = try #require(URL(string: "https://t.me/example_chat"))
        let meeting = try #require(URL(string: "https://zoom.us/j/123"))
        #expect(registry.transform(chat, for: schemes)?.absoluteString == "tg://resolve?domain=example_chat")
        #expect(registry.transform(meeting, for: schemes)?.absoluteString == "zoomus://zoom.us/join?action=join&confno=123")
        let chatSchemes = try #require(registrations[chatOnly])
        #expect(registry.transform(meeting, for: chatSchemes) == nil)
        #expect(registry.transform(TestFixtures.sampleURL, for: schemes) == nil)
    }

    @Test func prefersDeclaredSchemeOrderRegardlessOfDiscoveryOrder() throws {
        let url = try #require(URL(string: "https://zoom.us/j/123"))
        let registry = URLHandlerRegistry.builtIn
        #expect(registry.transform(url, for: ["zoomus", "zoommtg"])?.scheme == "zoommtg")
        #expect(registry.transform(url, for: ["zoomus"])?.scheme == "zoomus")
        #expect(registry.transform(url, for: ["unregistered"]) == nil)
    }

    @Test func rejectsOutputOutsideTheSelectedScheme() {
        struct MismatchedHandler: URLHandler {
            let schemes = ["notes"]
            func transform(_ url: URL, scheme: String) -> URL? { url }
        }

        let registry = URLHandlerRegistry(handlers: [MismatchedHandler()])
        #expect(registry.transform(TestFixtures.sampleURL, for: ["notes"]) == nil)
    }
}
