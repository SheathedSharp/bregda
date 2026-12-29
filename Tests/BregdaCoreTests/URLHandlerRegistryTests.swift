import Foundation
import Testing
@testable import BregdaCore

@Suite struct URLHandlerRegistryTests {
    private struct NotesHandler: URLHandler {
        let schemes = ["notes"]

        func transform(_ url: URL, scheme: String) -> URL? {
            guard url.host == "notes.example", url.path == "/document" else { return nil }
            return URL(string: "\(scheme)://document")
        }
    }

    @Test func oneAppCanHandleLinksFromDifferentServices() throws {
        let registry = URLHandlerRegistry(handlers: [ZoomURLHandler(), NotesHandler()])
        let app = TestFixtures.appURL("Multi-purpose App")
        let notesOnly = TestFixtures.appURL("Notes")
        let registrations = registry.registeredSchemes { url in
            switch url.scheme {
            case "zoomus": [app]
            case "notes": [app, notesOnly]
            default: []
            }
        }

        let schemes = try #require(registrations[app])
        #expect(schemes == ["zoomus", "notes"])
        let notes = try #require(URL(string: "https://notes.example/document"))
        let meeting = try #require(URL(string: "https://zoom.us/j/123"))
        #expect(registry.transform(notes, for: schemes)?.absoluteString == "notes://document")
        #expect(registry.transform(meeting, for: schemes)?.absoluteString == "zoomus://zoom.us/join?action=join&confno=123")
        let notesSchemes = try #require(registrations[notesOnly])
        #expect(registry.transform(meeting, for: notesSchemes) == nil)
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
