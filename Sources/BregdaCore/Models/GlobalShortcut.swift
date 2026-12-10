import AppKit
import Carbon.HIToolbox
import Foundation

public struct ShortcutModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt32

    public static let command = ShortcutModifiers(rawValue: 1 << 0)
    public static let shift = ShortcutModifiers(rawValue: 1 << 1)
    public static let option = ShortcutModifiers(rawValue: 1 << 2)
    public static let control = ShortcutModifiers(rawValue: 1 << 3)

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public init(eventModifierFlags: NSEvent.ModifierFlags) {
        var modifiers = ShortcutModifiers()
        if eventModifierFlags.contains(.command) { modifiers.insert(.command) }
        if eventModifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if eventModifierFlags.contains(.option) { modifiers.insert(.option) }
        if eventModifierFlags.contains(.control) { modifiers.insert(.control) }
        self = modifiers
    }

    public var nsModifierFlags: NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags()
        if contains(.command) { flags.insert(.command) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.option) { flags.insert(.option) }
        if contains(.control) { flags.insert(.control) }
        return flags
    }

    public var carbonModifiers: UInt32 {
        var value: UInt32 = 0
        if contains(.command) { value |= UInt32(cmdKey) }
        if contains(.shift) { value |= UInt32(shiftKey) }
        if contains(.option) { value |= UInt32(optionKey) }
        if contains(.control) { value |= UInt32(controlKey) }
        return value
    }

    public var displaySymbols: String {
        var symbols = ""
        if contains(.control) { symbols += "⌃" }
        if contains(.option) { symbols += "⌥" }
        if contains(.shift) { symbols += "⇧" }
        if contains(.command) { symbols += "⌘" }
        return symbols
    }
}

public struct GlobalShortcut: Codable, Equatable, Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: ShortcutModifiers

    public init(keyCode: UInt32, modifiers: ShortcutModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let defaultOpenPicker = GlobalShortcut(
        keyCode: UInt32(kVK_ANSI_B),
        modifiers: [.control, .option]
    )

    public static let modifierOnlyKeyCodes: Set<UInt32> = [
        UInt32(kVK_Command),
        UInt32(kVK_RightCommand),
        UInt32(kVK_Shift),
        UInt32(kVK_RightShift),
        UInt32(kVK_Option),
        UInt32(kVK_RightOption),
        UInt32(kVK_Control),
        UInt32(kVK_RightControl),
        UInt32(kVK_CapsLock),
        UInt32(kVK_Function),
    ]

    public static let functionKeyCodes: Set<UInt32> = [
        UInt32(kVK_F1), UInt32(kVK_F2), UInt32(kVK_F3), UInt32(kVK_F4), UInt32(kVK_F5),
        UInt32(kVK_F6), UInt32(kVK_F7), UInt32(kVK_F8), UInt32(kVK_F9), UInt32(kVK_F10),
        UInt32(kVK_F11), UInt32(kVK_F12), UInt32(kVK_F13), UInt32(kVK_F14), UInt32(kVK_F15),
        UInt32(kVK_F16), UInt32(kVK_F17), UInt32(kVK_F18), UInt32(kVK_F19), UInt32(kVK_F20),
    ]

    public var isValid: Bool {
        if Self.modifierOnlyKeyCodes.contains(keyCode) { return false }
        if Self.keyLabel(for: keyCode) == nil { return false }
        if Self.functionKeyCodes.contains(keyCode) { return true }
        let required = modifiers.intersection([.command, .option, .control])
        return !required.isEmpty
    }

    public var displayString: String {
        modifiers.displaySymbols + (Self.keyLabel(for: keyCode) ?? "?")
    }

    public var menuKeyEquivalent: String {
        guard let label = Self.keyLabel(for: keyCode) else { return "" }
        switch label {
        case "Space":
            return " "
        case "↩", "⇥", "⎋", "⌫", "⌦", "↑", "↓", "←", "→":
            return ""
        default:
            if label.count == 1, let scalar = label.unicodeScalars.first, scalar.isASCII {
                return String(label.lowercased())
            }
            return ""
        }
    }

    public static func keyLabel(for keyCode: UInt32) -> String? {
        keyLabels[keyCode]
    }

    private static let keyLabels: [UInt32: String] = {
        var labels: [UInt32: String] = [:]

        let letters: [(UInt32, String)] = [
            (UInt32(kVK_ANSI_A), "A"), (UInt32(kVK_ANSI_B), "B"), (UInt32(kVK_ANSI_C), "C"),
            (UInt32(kVK_ANSI_D), "D"), (UInt32(kVK_ANSI_E), "E"), (UInt32(kVK_ANSI_F), "F"),
            (UInt32(kVK_ANSI_G), "G"), (UInt32(kVK_ANSI_H), "H"), (UInt32(kVK_ANSI_I), "I"),
            (UInt32(kVK_ANSI_J), "J"), (UInt32(kVK_ANSI_K), "K"), (UInt32(kVK_ANSI_L), "L"),
            (UInt32(kVK_ANSI_M), "M"), (UInt32(kVK_ANSI_N), "N"), (UInt32(kVK_ANSI_O), "O"),
            (UInt32(kVK_ANSI_P), "P"), (UInt32(kVK_ANSI_Q), "Q"), (UInt32(kVK_ANSI_R), "R"),
            (UInt32(kVK_ANSI_S), "S"), (UInt32(kVK_ANSI_T), "T"), (UInt32(kVK_ANSI_U), "U"),
            (UInt32(kVK_ANSI_V), "V"), (UInt32(kVK_ANSI_W), "W"), (UInt32(kVK_ANSI_X), "X"),
            (UInt32(kVK_ANSI_Y), "Y"), (UInt32(kVK_ANSI_Z), "Z"),
        ]
        for (code, label) in letters { labels[code] = label }

        let digits: [(UInt32, String)] = [
            (UInt32(kVK_ANSI_0), "0"), (UInt32(kVK_ANSI_1), "1"), (UInt32(kVK_ANSI_2), "2"),
            (UInt32(kVK_ANSI_3), "3"), (UInt32(kVK_ANSI_4), "4"), (UInt32(kVK_ANSI_5), "5"),
            (UInt32(kVK_ANSI_6), "6"), (UInt32(kVK_ANSI_7), "7"), (UInt32(kVK_ANSI_8), "8"),
            (UInt32(kVK_ANSI_9), "9"),
        ]
        for (code, label) in digits { labels[code] = label }

        labels[UInt32(kVK_Space)] = "Space"
        labels[UInt32(kVK_Return)] = "↩"
        labels[UInt32(kVK_Tab)] = "⇥"
        labels[UInt32(kVK_Escape)] = "⎋"
        labels[UInt32(kVK_Delete)] = "⌫"
        labels[UInt32(kVK_ForwardDelete)] = "⌦"
        labels[UInt32(kVK_UpArrow)] = "↑"
        labels[UInt32(kVK_DownArrow)] = "↓"
        labels[UInt32(kVK_LeftArrow)] = "←"
        labels[UInt32(kVK_RightArrow)] = "→"

        let punctuation: [(UInt32, String)] = [
            (UInt32(kVK_ANSI_Minus), "-"), (UInt32(kVK_ANSI_Equal), "="),
            (UInt32(kVK_ANSI_LeftBracket), "["), (UInt32(kVK_ANSI_RightBracket), "]"),
            (UInt32(kVK_ANSI_Backslash), "\\"), (UInt32(kVK_ANSI_Semicolon), ";"),
            (UInt32(kVK_ANSI_Quote), "'"), (UInt32(kVK_ANSI_Comma), ","),
            (UInt32(kVK_ANSI_Period), "."), (UInt32(kVK_ANSI_Slash), "/"),
            (UInt32(kVK_ANSI_Grave), "`"),
        ]
        for (code, label) in punctuation { labels[code] = label }

        let functionKeys: [(UInt32, String)] = [
            (UInt32(kVK_F1), "F1"), (UInt32(kVK_F2), "F2"), (UInt32(kVK_F3), "F3"),
            (UInt32(kVK_F4), "F4"), (UInt32(kVK_F5), "F5"), (UInt32(kVK_F6), "F6"),
            (UInt32(kVK_F7), "F7"), (UInt32(kVK_F8), "F8"), (UInt32(kVK_F9), "F9"),
            (UInt32(kVK_F10), "F10"), (UInt32(kVK_F11), "F11"), (UInt32(kVK_F12), "F12"),
            (UInt32(kVK_F13), "F13"), (UInt32(kVK_F14), "F14"), (UInt32(kVK_F15), "F15"),
            (UInt32(kVK_F16), "F16"), (UInt32(kVK_F17), "F17"), (UInt32(kVK_F18), "F18"),
            (UInt32(kVK_F19), "F19"), (UInt32(kVK_F20), "F20"),
        ]
        for (code, label) in functionKeys { labels[code] = label }

        return labels
    }()
}

public enum GlobalShortcutPreference: Codable, Equatable, Sendable {
    case shortcut(GlobalShortcut)
    case disabled
}