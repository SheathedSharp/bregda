import Foundation
import Testing
@testable import BregdaCore

@Suite struct ZoomURLHandlerTests {
    private let handler = ZoomURLHandler()

    @Test(arguments: ["zoom.us", "US02WEB.ZOOM.US", "team.eu.zoom.us"])
    func convertsMeetingIDAndKeepsHost(host: String) throws {
        let url = try #require(URL(string: "https://\(host)/j/0123456789?confno=999&action=start#success"))
        #expect(handler.transform(url, scheme: "zoommtg")?.absoluteString ==
            "zoommtg://\(host.lowercased())/join?action=join&confno=0123456789")
    }

    @Test(arguments: ["a%2Bb%26c%3Dd%2Fe%2520%20f", "", "a+b%2bc"])
    func preservesEncodedPassword(password: String) throws {
        let url = try #require(URL(string: "https://zoom.us/j/12345?p%77d=\(password)&utm_source=test"))
        #expect(handler.transform(url, scheme: "zoommtg")?.absoluteString ==
            "zoommtg://zoom.us/join?action=join&confno=12345&pwd=\(password)")
    }

    @Test(arguments: [
        "https://notzoom.us/j/12345",
        "https://zoom.us.example.com/j/12345",
        "https://zoom.us@evil.example/j/12345",
        "https://evil.example@zoom.us/j/12345",
        "https://%FF@zoom.us/j/12345",
        "https://user:%FF@zoom.us/j/12345",
        "https://.zoom.us/j/12345",
        "https://zoom.us:8443/j/12345",
        "https://zoom.us:999999999999999999999999999/j/12345",
        "http://zoom.us/j/12345",
        "https://zoomgov.com/j/12345",
        "https://zoom.us/my/example",
        "https://zoom.us/w/12345",
        "https://zoom.us/wc/join/12345",
        "https://zoom.us/j/",
        "https://zoom.us/j/12345/extra",
        "https://zoom.us/j/12345/",
        "https://zoom.us/j/12345abc",
        "https://zoom.us/j/%31%32",
        "https://zoom.us/j/12345?pwd=one&pwd=two",
        "https://zoom.us/j/12345?tk=registration",
        "https://zoom.us/j/12345?pwd=a%2Bb&tk=registration",
        "https://zoom.us/j/12345?t%6B=registration",
        "zoommtg://zoom.us/join?action=join&confno=12345",
    ])
    func rejectsUnsupportedLinks(link: String) throws {
        let url = try #require(URL(string: link))
        #expect(handler.transform(url, scheme: "zoommtg") == nil)
    }

    @Test func acceptsExplicitDefaultHTTPSPort() throws {
        let url = try #require(URL(string: "https://zoom.us:443/j/12345"))
        #expect(handler.transform(url, scheme: "zoommtg")?.absoluteString == "zoommtg://zoom.us/join?action=join&confno=12345")
    }
}
