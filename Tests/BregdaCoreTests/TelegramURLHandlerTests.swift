import Foundation
import Testing
@testable import BregdaCore

@Suite struct TelegramURLHandlerTests {
    @Test(arguments: [
        ("https://t.me/example_chat", "tg://resolve?domain=example_chat"),
        ("https://T.ME:443/ExampleUser/?profile", "tg://resolve?domain=ExampleUser&profile"),
        ("https://telegram.me/example_chat/42", "tg://resolve?domain=example_chat&post=42"),
        ("https://telegram.dog/example_chat/42", "tg://resolve?domain=example_chat&post=42"),
        ("https://t.me/example_chat/42?comment=7", "tg://resolve?domain=example_chat&post=42&comment=7"),
        ("https://t.me/example_chat/9/42", "tg://resolve?domain=example_chat&post=42&thread=9"),
        ("https://t.me/c/1234567890/42?single", "tg://privatepost?channel=1234567890&post=42&single"),
        ("https://t.me/c/1234567890/9/42", "tg://privatepost?channel=1234567890&post=42&thread=9"),
        ("https://t.me/c/1234567890/42?thread=9", "tg://privatepost?channel=1234567890&post=42&thread=9"),
    ])
    func mapsNavigationLinks(link: String, expected: String) throws {
        let url = try #require(URL(string: link))
        #expect(URLHandlerRegistry.builtIn.transform(url, for: ["tg"])?.absoluteString == expected)
    }

    @Test(arguments: [
        "http://t.me/example_chat", "https://not-t.me/example_chat", "https://t.me.example.org/example_chat",
        "https://user@t.me/example_chat", "https://%FF@t.me/example_chat", "https://t.me:8443/example_chat",
        "https://t.me/", "https://t.me//example_chat", "https://t.me/example%2Fchat", "https://t.me/example-chat",
        "https://t.me/12345", "https://t.me/example__chat", "https://t.me/example_", "https://t.me/iv/42",
        "https://t.me/example_chat/0", "https://t.me/example_chat/42/extra", "https://t.me/c/123456",
        "https://t.me/c/channel/42", "https://t.me/c/123/0", "https://t.me/example_chat?thread=9",
        "https://t.me/example_chat/42?thread=1&thread=2", "https://t.me/example_chat/1/42?thread=2",
        "https://t.me/example_chat/42?comment=1%26post%3D7", "https://t.me/example_chat/42?post=7",
        "https://t.me/login/12345", "https://t.me/LOGIN/12345", "https://t.me/proxy?server=example.org",
        "https://t.me/share/url", "https://t.me/+123456789", "https://t.me/example_bot?start=test",
        "https://t.me/joinchat/example", "https://t.me/s/example_chat/42", "https://t.me/addstickers/12345",
    ])
    func leavesUnsupportedLinksInTheBrowser(link: String) throws {
        let url = try #require(URL(string: link))
        #expect(URLHandlerRegistry.builtIn.transform(url, for: ["tg"]) == nil)
    }
}
