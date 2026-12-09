import AppKit
import Carbon.HIToolbox
import Foundation
import BregdaCore

public enum PanelCommand: Equatable, Sendable {
    case picker(PickerInput)
    case openPreferences
}

public enum KeyEventTranslator {
    /// Physical ANSI & Numpad key codes for digits 1...9 so shortcuts work identically
    /// regardless of whether English or Chinese IME input source is active.
    private static let digitKeyCodes: [UInt16: Int] = [
        UInt16(kVK_ANSI_1): 1,
        UInt16(kVK_ANSI_2): 2,
        UInt16(kVK_ANSI_3): 3,
        UInt16(kVK_ANSI_4): 4,
        UInt16(kVK_ANSI_5): 5,
        UInt16(kVK_ANSI_6): 6,
        UInt16(kVK_ANSI_7): 7,
        UInt16(kVK_ANSI_8): 8,
        UInt16(kVK_ANSI_9): 9,
        UInt16(kVK_ANSI_Keypad1): 1,
        UInt16(kVK_ANSI_Keypad2): 2,
        UInt16(kVK_ANSI_Keypad3): 3,
        UInt16(kVK_ANSI_Keypad4): 4,
        UInt16(kVK_ANSI_Keypad5): 5,
        UInt16(kVK_ANSI_Keypad6): 6,
        UInt16(kVK_ANSI_Keypad7): 7,
        UInt16(kVK_ANSI_Keypad8): 8,
        UInt16(kVK_ANSI_Keypad9): 9,
    ]

    public static func translate(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        characters: String?,
        modifierFlags: NSEvent.ModifierFlags,
        mode: PickerMode
    ) -> PanelCommand? {
        let flags = modifierFlags.intersection([.command, .option, .control, .shift])
        let hasCommand = flags.contains(.command)
        let hasControl = flags.contains(.control)
        let hasOption = flags.contains(.option)

        // Command shortcuts (work in all IME layouts via physical keyCode)
        if hasCommand && !hasControl && !hasOption {
            if let digit = digitKeyCodes[keyCode] {
                return .picker(.digit(digit, command: true))
            }
            switch Int(keyCode) {
            case kVK_ANSI_C:
                return .picker(.copyURL)
            case kVK_ANSI_D:
                if case .profiles = mode {
                    return .picker(.setDefaultProfile)
                }
                return nil
            case kVK_ANSI_T:
                return .picker(.toggleCleanURL)
            case kVK_ANSI_Comma:
                return .openPreferences
            default:
                return nil
            }
        }

        // Emacs / terminal Ctrl+N / Ctrl+P navigation
        if hasControl && !hasCommand && !hasOption {
            switch Int(keyCode) {
            case kVK_ANSI_N:
                return .picker(.moveDown)
            case kVK_ANSI_P:
                return .picker(.moveUp)
            default:
                return nil
            }
        }

        guard !hasCommand && !hasControl && !hasOption else {
            return nil
        }

        // Core structural keys
        switch Int(keyCode) {
        case kVK_Escape:
            return .picker(.escape)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            return .picker(.confirm)
        case kVK_UpArrow:
            return .picker(.moveUp)
        case kVK_DownArrow:
            return .picker(.moveDown)
        case kVK_RightArrow, kVK_Tab:
            if case .browsers = mode {
                return .picker(.drillIn)
            }
            return .picker(.moveDown)
        case kVK_LeftArrow:
            if case .profiles = mode {
                return .picker(.back)
            }
            return nil
        case kVK_Delete:
            if case .profiles = mode {
                return .picker(.backspace)
            }
            return nil
        default:
            break
        }

        // Digits 1...9 (unmodified, no Shift so !@# aren't confused)
        if !flags.contains(.shift), let digit = digitKeyCodes[keyCode] {
            return .picker(.digit(digit, command: false))
        }

        switch mode {
        case .browsers:
            // Vim-style navigation in browser list when unmodified
            if !flags.contains(.shift) {
                switch Int(keyCode) {
                case kVK_ANSI_J:
                    return .picker(.moveDown)
                case kVK_ANSI_K:
                    return .picker(.moveUp)
                case kVK_ANSI_L:
                    return .picker(.drillIn)
                default:
                    break
                }
            }
            return nil

        case .profiles:
            // Live Spotlight filtering in profile list
            guard let chars = characters ?? charactersIgnoringModifiers,
                  chars.count == 1,
                  let ch = chars.first,
                  !ch.isNewline,
                  let scalar = ch.unicodeScalars.first,
                  scalar.value >= 0x20,
                  scalar.value != 0x7F
            else {
                return nil
            }
            return .picker(.typeCharacter(ch))
        }
    }
}
