import Foundation
import Testing
@testable import BregdaCore

@Suite struct BrowserLaunchPlanTests {
    private let url = URL(string: "https://example.com")!
    private let exec = URL(fileURLWithPath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")

    @Test func safariOpensViaWorkspaceURL() {
        let safari = TestFixtures.safari()
        let strategy = BrowserLaunchPlan.build(
            browser: safari,
            explicitProfile: nil,
            url: url,
            isBrowserAlreadyRunning: false,
            executableURL: nil
        )
        #expect(strategy == .workspaceOpenURL(appURL: safari.appURL, url: url))
    }

    @Test func chromeWithoutPinnedProfileUsesWorkspaceOpenURL() {
        let chrome = TestFixtures.chrome(defaultProfile: nil)
        let strategy = BrowserLaunchPlan.build(
            browser: chrome,
            explicitProfile: nil,
            url: url,
            isBrowserAlreadyRunning: true,
            executableURL: exec
        )
        #expect(strategy == .workspaceOpenURL(appURL: chrome.appURL, url: url))
    }

    @Test func chromeWithPinnedDefaultWhenNotRunningUsesWorkspaceOpenApplication() {
        let chrome = TestFixtures.chrome(defaultProfile: "Default")
        let strategy = BrowserLaunchPlan.build(
            browser: chrome,
            explicitProfile: nil,
            url: url,
            isBrowserAlreadyRunning: false,
            executableURL: exec
        )
        guard case let .workspaceOpenApplication(appURL, arguments, createsNewInstance) = strategy else {
            Issue.record("Expected workspaceOpenApplication")
            return
        }
        #expect(appURL == chrome.appURL)
        #expect(arguments == ["--profile-directory=Default", url.absoluteString])
        #expect(createsNewInstance == false)
        #expect(!arguments.contains("--args"))
    }

    @Test func chromeWithPinnedDefaultWhenRunningUsesDirectExecutable() {
        let chrome = TestFixtures.chrome(defaultProfile: "Profile 1")
        let strategy = BrowserLaunchPlan.build(
            browser: chrome,
            explicitProfile: nil,
            url: url,
            isBrowserAlreadyRunning: true,
            executableURL: exec
        )
        #expect(strategy == .directExecutable(
            executableURL: exec,
            arguments: ["--profile-directory=Profile 1", url.absoluteString],
            activateBundleID: chrome.bundleIdentifier
        ))
    }

    @Test func chromeExplicitProfileNotRunningUsesWorkspaceApplication() {
        let chrome = TestFixtures.chrome()
        let profile = BrowserProfile(
            directoryName: "Profile 2",
            browserBundleID: chrome.bundleIdentifier,
            displayName: "Profile 2"
        )
        let strategy = BrowserLaunchPlan.build(
            browser: chrome,
            explicitProfile: profile,
            url: url,
            isBrowserAlreadyRunning: false,
            executableURL: exec
        )
        guard case let .workspaceOpenApplication(appURL, arguments, _) = strategy else {
            Issue.record("Expected workspaceOpenApplication")
            return
        }
        #expect(appURL == chrome.appURL)
        #expect(arguments.first == "--profile-directory=Profile 2")
    }

    @Test(arguments: ["zoommtg", "zoomus"])
    func meetingURLUsesRegisteredSchemeOnlyForMeetingApp(scheme: String) throws {
        let meeting = try #require(URL(string: "https://us02web.zoom.us/j/123456789?pwd=a%2Bb%25&from=invite"))
        let join = try #require(URL(string: "\(scheme)://us02web.zoom.us/join?action=join&confno=123456789&pwd=a%2Bb%25"))
        let zoom = TestFixtures.zoom(schemes: [scheme])
        let safari = TestFixtures.safari()
        let chrome = TestFixtures.chrome(defaultProfile: "Profile 1")

        #expect(BrowserLaunchPlan.build(
            browser: zoom, explicitProfile: nil, url: meeting, isBrowserAlreadyRunning: true, executableURL: nil
        ) == .workspaceOpenURL(appURL: zoom.appURL, url: join))
        #expect(BrowserLaunchPlan.build(
            browser: safari, explicitProfile: nil, url: meeting, isBrowserAlreadyRunning: false, executableURL: nil
        ) == .workspaceOpenURL(appURL: safari.appURL, url: meeting))
        #expect(BrowserLaunchPlan.build(
            browser: chrome, explicitProfile: nil, url: meeting, isBrowserAlreadyRunning: true, executableURL: exec
        ) == .directExecutable(
            executableURL: exec,
            arguments: ["--profile-directory=Profile 1", meeting.absoluteString],
            activateBundleID: chrome.bundleIdentifier
        ))
    }

    @Test(arguments: ["https://example.com", "https://zoom.us/j/12345?tk=registration"])
    func zoomCannotLaunchUnsupportedURL(link: String) throws {
        let unsupportedURL = try #require(URL(string: link))
        #expect(BrowserLaunchPlan.build(
            browser: TestFixtures.zoom(), explicitProfile: nil, url: unsupportedURL,
            isBrowserAlreadyRunning: false, executableURL: nil
        ) == .unsupportedURL)
    }
}
