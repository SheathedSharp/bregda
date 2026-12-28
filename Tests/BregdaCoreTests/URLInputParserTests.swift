import Foundation
import Testing
@testable import BregdaCore

@Suite struct URLInputParserTests {
    @Test func httpsAndHttpURLs() {
        let https = URLInputParser.parse("https://example.com/path?q=1")
        #expect(https?.absoluteString.contains("example.com") == true)

        let http = URLInputParser.parse("http://example.org/")
        #expect(http?.scheme == "http")
        #expect(http?.host == "example.org")
    }

    @Test func fileURL() {
        let file = URLInputParser.parse("file:///Users/test/Desktop/doc.pdf")
        #expect(file?.isFileURL == true)
        #expect(file?.path.isEmpty == false)
    }

    @Test func whitespaceTrimAndWrapping() {
        #expect(URLInputParser.parse("  https://example.com  ")?.host == "example.com")
        #expect(URLInputParser.parse("<https://example.com>")?.host == "example.com")
        #expect(URLInputParser.parse("\"https://example.com\"")?.host == "example.com")
        #expect(URLInputParser.parse("'https://example.com'")?.host == "example.com")
        #expect(URLInputParser.parse("(https://example.com)")?.host == "example.com")
    }

    @Test func wikipediaParenthesisInPath() {
        let url = URLInputParser.parse("https://en.wikipedia.org/wiki/Swift_(programming_language)")
        #expect(url?.path.contains("Swift_(programming_language)") == true)
    }

    @Test func nonASCIIPathsAndQueries() {
        let path = URLInputParser.parse("https://example.com/中文/路径")
        #expect(path != nil)
        let query = URLInputParser.parse("https://example.com/search?q=你好")
        #expect(query != nil)
    }

    @Test func bareLocalhostIPv4IPv6() {
        #expect(URLInputParser.parse("localhost:3000/api")?.host == "localhost")
        #expect(URLInputParser.parse("127.0.0.1:8080")?.host == "127.0.0.1")
        #expect(URLInputParser.parse("[::1]:8080")?.host == "::1")
    }

    @Test func bareDomainHTTPS() {
        let url = URLInputParser.parse("github.com/apple/swift?x=1")
        #expect(url?.scheme == "https")
        #expect(url?.host == "github.com")
        let port = URLInputParser.parse("sub.domain.dev:8080/x")
        #expect(port?.host == "sub.domain.dev")
    }

    @Test func rejectsInvalidInput() {
        #expect(URLInputParser.parse("hello world") == nil)
        #expect(URLInputParser.parse("line one\nline two") == nil)
        #expect(URLInputParser.parse("javascript:alert(1)") == nil)
        #expect(URLInputParser.parse("mailto:a@b.com") == nil)
        #expect(URLInputParser.parse("alex@gmail.com") == nil)
        #expect(URLInputParser.parse("https://foo bar.com/path") == nil)
        #expect(URLInputParser.parse("[invalid]") == nil)
        #expect(URLInputParser.parse("(https://a.com) (https://b.com)") == nil)
        #expect(URLInputParser.parse("https://") == nil)
        #expect(URLInputParser.parse("") == nil)
        #expect(URLInputParser.parse("   ") == nil)
    }

    @Test func unwrapsBregdaDeepLinksAndBookmarklets() {
        let openLink = URL(string: "bregda://open?url=https%3A%2F%2Fgithub.com%2Fapple%2Fswift%3Fa%3D1")!
        let openPayload = URLInputParser.unwrapBregdaScheme(openLink)
        #expect(openPayload?.targetURL.absoluteString == "https://github.com/apple/swift?a=1")
        #expect(openPayload?.forcePicker == false)

        let chooseLink = URL(string: "bregda://choose?url=https%3A%2F%2Fexample.com%2Fdocs")!
        let choosePayload = URLInputParser.unwrapBregdaScheme(chooseLink)
        #expect(choosePayload?.targetURL.absoluteString == "https://example.com/docs")
        #expect(choosePayload?.forcePicker == true)

        let flagLink = URL(string: "bregda://open?url=github.com/test&choose=1")!
        let flagPayload = URLInputParser.unwrapBregdaScheme(flagLink)
        #expect(flagPayload?.targetURL.absoluteString == "https://github.com/test")
        #expect(flagPayload?.forcePicker == true)

        let directLink = URL(string: "bregda://https://example.org/hello")!
        let directPayload = URLInputParser.unwrapBregdaScheme(directLink)
        #expect(directPayload?.targetURL.absoluteString == "https://example.org/hello")
        #expect(directPayload?.forcePicker == false)

        #expect(URLInputParser.unwrapBregdaScheme(URL(string: "https://example.com")!) == nil)
        #expect(URLInputParser.unwrapBregdaScheme(URL(string: "bregda://open?url=bregda://loop")!) == nil)
    }
}