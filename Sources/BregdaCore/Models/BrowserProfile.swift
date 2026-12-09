import Foundation

public struct BrowserProfile: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let directoryName: String
    public let displayName: String
    public let accountEmail: String?
    public let avatarImageURL: URL?
    public let accentColorHex: String?
    public var isDefault: Bool
    public let isLastUsed: Bool
    public let activeTime: Double?

    public init(
        directoryName: String,
        browserBundleID: String,
        displayName: String,
        accountEmail: String? = nil,
        avatarImageURL: URL? = nil,
        accentColorHex: String? = nil,
        isDefault: Bool = false,
        isLastUsed: Bool = false,
        activeTime: Double? = nil
    ) {
        self.id = "\(browserBundleID)::\(directoryName)"
        self.directoryName = directoryName
        self.displayName = displayName
        self.accountEmail = accountEmail
        self.avatarImageURL = avatarImageURL
        self.accentColorHex = accentColorHex
        self.isDefault = isDefault
        self.isLastUsed = isLastUsed
        self.activeTime = activeTime
    }
}

public enum ProfileLoadState: Equatable, Sendable {
    case notSupported
    case loading
    case loaded([BrowserProfile])
    case permissionRequired(expectedDirectoryURL: URL)
    case notFound(expectedDirectoryURL: URL)
    case failed(String)
}