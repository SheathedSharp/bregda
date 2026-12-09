import Foundation
import Testing
@testable import BregdaCore

@Suite struct ChromiumLocalStateParserTests {
    private let baseURL = URL(fileURLWithPath: "/Users/test/Library/Application Support/Google/Chrome")

  private var sampleJSON: String {
        """
        {
          "profile": {
            "last_used": "Profile 1",
            "info_cache": {
              "Default": {
                "name": "Person 1",
                "user_name": "one@example.com",
                "gaia_picture_file_name": "Google Profile.png",
                "profile_highlight_color": -12345678,
                "active_time": 100.0,
                "is_omitted_from_profile_list": false,
                "is_ephemeral": false
              },
              "Profile 1": {
                "shortcut_name": "Work",
                "user_name": "work@example.com",
                "active_time": 200.0
              },
              "Profile 2": {
                "name": "Hidden",
                "is_omitted_from_profile_list": true
              },
              "Profile 3": {
                "name": "Ephemeral",
                "is_ephemeral": true
              }
            }
          }
        }
        """
    }

    @Test func parsesProfilesWithDefaultLastUsedAndColors() throws {
        let data = Data(sampleJSON.utf8)
        let profiles = try ChromiumLocalStateParser.parse(
            data: data,
            browserBundleID: "com.google.Chrome",
            baseDirectoryURL: baseURL,
            pinnedDefaultDirectory: nil
        )

        #expect(profiles.count == 2)
        #expect(profiles[0].directoryName == "Default")
        #expect(profiles[0].isDefault)
        #expect(!profiles[1].isDefault)
        #expect(profiles[1].isLastUsed)
        #expect(profiles[1].displayName == "Work")
        #expect(profiles[0].accountEmail == "one@example.com")
        #expect(profiles[0].avatarImageURL?.lastPathComponent == "Google Profile.png")

        let argb = UInt32(bitPattern: Int32(truncatingIfNeeded: -12345678))
        let r = (argb >> 16) & 0xFF
        let g = (argb >> 8) & 0xFF
        let b = argb & 0xFF
        let expected = String(format: "#%02X%02X%02X", r, g, b)
        #expect(profiles[0].accentColorHex == expected)
    }

    @Test func pinnedDefaultOverridesDefaultDirectory() throws {
        let data = Data(sampleJSON.utf8)
        let profiles = try ChromiumLocalStateParser.parse(
            data: data,
            browserBundleID: "com.google.Chrome",
            baseDirectoryURL: baseURL,
            pinnedDefaultDirectory: "Profile 1"
        )
        #expect(profiles.first(where: { $0.directoryName == "Profile 1" })?.isDefault == true)
        #expect(profiles.first(where: { $0.directoryName == "Default" })?.isDefault == false)
    }

    @Test func deletedPinnedDefaultFallsBackToDefaultDirectory() throws {
        let data = Data(sampleJSON.utf8)
        let profiles = try ChromiumLocalStateParser.parse(
            data: data,
            browserBundleID: "com.google.Chrome",
            baseDirectoryURL: baseURL,
            pinnedDefaultDirectory: "Profile 99"
        )
        #expect(profiles.first(where: { $0.directoryName == "Default" })?.isDefault == true)
        #expect(profiles.filter(\.isDefault).count == 1)
    }

    @Test func malformedJSONThrows() {
        let data = Data("{".utf8)
        #expect(throws: ChromiumLocalStateParserError.malformedJSON) {
            try ChromiumLocalStateParser.parse(
                data: data,
                browserBundleID: "com.google.Chrome",
                baseDirectoryURL: baseURL,
                pinnedDefaultDirectory: nil
            )
        }
    }
}