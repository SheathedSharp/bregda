import Foundation

public enum ChromiumLocalStateParserError: Error, Sendable {
    case malformedJSON
}

public enum ChromiumLocalStateParser {
    private struct LocalStateRoot: Decodable {
        let profile: ProfileSection

        struct ProfileSection: Decodable {
            let infoCache: [String: ProfileInfo]?
            let lastUsed: String?

            enum CodingKeys: String, CodingKey {
                case infoCache = "info_cache"
                case lastUsed = "last_used"
            }
        }

        struct ProfileInfo: Decodable {
            let name: String?
            let shortcutName: String?
            let gaiaName: String?
            let userName: String?
            let gaiaPictureFileName: String?
            let profileHighlightColor: Double?
            let defaultAvatarFillColor: Double?
            let activeTime: Double?
            let isOmittedFromProfileList: Bool?
            let isEphemeral: Bool?

            enum CodingKeys: String, CodingKey {
                case name
                case shortcutName = "shortcut_name"
                case gaiaName = "gaia_name"
                case userName = "user_name"
                case gaiaPictureFileName = "gaia_picture_file_name"
                case profileHighlightColor = "profile_highlight_color"
                case defaultAvatarFillColor = "default_avatar_fill_color"
                case activeTime = "active_time"
                case isOmittedFromProfileList = "is_omitted_from_profile_list"
                case isEphemeral = "is_ephemeral"
            }
        }
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let t = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func displayName(for directoryName: String, info: LocalStateRoot.ProfileInfo) -> String {
        trimmedNonEmpty(info.name)
            ?? trimmedNonEmpty(info.shortcutName)
            ?? trimmedNonEmpty(info.gaiaName)
            ?? directoryName
    }

    private static func accentHex(from rawInt: Double?) -> String? {
        guard let rawInt, rawInt.isFinite, rawInt >= Double(Int64.min), rawInt <= Double(Int64.max) else {
            return nil
        }
        let intVal = Int64(rawInt)
        let argb = UInt32(bitPattern: Int32(truncatingIfNeeded: intVal))
        let r = (argb >> 16) & 0xFF
        let g = (argb >> 8) & 0xFF
        let b = argb & 0xFF
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    public static func parse(
        data: Data,
        browserBundleID: String,
        baseDirectoryURL: URL,
        pinnedDefaultDirectory: String?
    ) throws -> [BrowserProfile] {
        let decoder = JSONDecoder()
        guard let root = try? decoder.decode(LocalStateRoot.self, from: data) else {
            throw ChromiumLocalStateParserError.malformedJSON
        }

        let lastUsed = root.profile.lastUsed
        let infoCache = root.profile.infoCache ?? [:]
        var profiles: [BrowserProfile] = []

        for (directoryName, info) in infoCache {
            if info.isOmittedFromProfileList == true || info.isEphemeral == true {
                continue
            }

            let display = displayName(for: directoryName, info: info)
            let email = trimmedNonEmpty(info.userName)
            var avatarURL: URL?
            if let fileName = trimmedNonEmpty(info.gaiaPictureFileName) {
                avatarURL = baseDirectoryURL
                    .appendingPathComponent(directoryName)
                    .appendingPathComponent(fileName)
            }
            let accent = accentHex(from: info.profileHighlightColor)
                ?? accentHex(from: info.defaultAvatarFillColor)
            let isLastUsed = directoryName == lastUsed

            profiles.append(
                BrowserProfile(
                    directoryName: directoryName,
                    browserBundleID: browserBundleID,
                    displayName: display,
                    accountEmail: email,
                    avatarImageURL: avatarURL,
                    accentColorHex: accent,
                    isDefault: false,
                    isLastUsed: isLastUsed,
                    activeTime: info.activeTime
                )
            )
        }

        let pinnedExists = pinnedDefaultDirectory.map { pinned in
            profiles.contains { $0.directoryName == pinned }
        } ?? false
        let hasDefaultDir = profiles.contains { $0.directoryName == "Default" }
        for index in profiles.indices {
            let dir = profiles[index].directoryName
            if pinnedExists, let pinned = pinnedDefaultDirectory {
                profiles[index].isDefault = dir == pinned
            } else if dir == "Default" {
                profiles[index].isDefault = true
            } else if !hasDefaultDir, profiles[index].isLastUsed {
                profiles[index].isDefault = true
            }
        }
        if !profiles.contains(where: \.isDefault), let first = profiles.indices.first {
            profiles[first].isDefault = true
        }

        profiles.sort { lhs, rhs in
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
            if lhs.directoryName == "Default" && rhs.directoryName != "Default" { return true }
            if rhs.directoryName == "Default" && lhs.directoryName != "Default" { return false }
            let lhsTime = lhs.activeTime ?? 0
            let rhsTime = rhs.activeTime ?? 0
            if lhsTime != rhsTime { return lhsTime > rhsTime }
            let nameCmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if nameCmp != .orderedSame { return nameCmp == .orderedAscending }
            return lhs.directoryName < rhs.directoryName
        }

        return profiles
    }
}