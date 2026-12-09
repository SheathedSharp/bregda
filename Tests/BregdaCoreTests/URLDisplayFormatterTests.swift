import Foundation
import Testing
@testable import BregdaCore

@Suite struct URLDisplayFormatterTests {
    @Test func httpsTrackingParamsCountedAndStripped() {
        let url = URL(string: "https://www.example.com/path?fbclid=abc&utm_campaign=x&keep=1")!
        let formatted = URLDisplayFormatter.format(url)
        #expect(formatted.isSecure)
        #expect(formatted.displayHost == "example.com")
        #expect(formatted.trackingParameterCount == 2)
        #expect(formatted.displayPath == "/path?fbclid=abc&utm_campaign=x&keep=1")
        #expect(formatted.cleanDisplayPath == "/path?keep=1")
        #expect(formatted.cleanedURL.absoluteString == "https://www.example.com/path?keep=1")
    }

    @Test func rootURL() {
        let url = URL(string: "https://example.com/")!
        let formatted = URLDisplayFormatter.format(url)
        #expect(formatted.displayPath.isEmpty)
        #expect(formatted.host == "example.com")
    }

    @Test func fileURLUsesFilename() {
        let url = URL(fileURLWithPath: "/Users/me/Documents/report.pdf")
        let formatted = URLDisplayFormatter.format(url)
        #expect(formatted.host == "report.pdf")
        #expect(formatted.displayHost == "report.pdf")
    }

    @Test func nonASCIIPath() {
        let url = URL(string: "https://example.com/你好/世界")!
        let formatted = URLDisplayFormatter.format(url)
        #expect(formatted.displayPath.contains("你好"))
    }
}