import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import BregdaCore

@Suite struct GlobalShortcutTests {
    @Test func defaultShortcutDisplay() {
        #expect(GlobalShortcut.defaultOpenPicker.displayString == "⌃⌥B")
    }

    @Test func modifierDisplayOrder() {
        let modifiers: ShortcutModifiers = [.control, .option, .shift, .command]
        #expect(modifiers.displaySymbols == "⌃⌥⇧⌘")
    }

    @Test func modifierRoundTrip() {
        let original: ShortcutModifiers = [.control, .option]
        let flags = original.nsModifierFlags
        let roundTrip = ShortcutModifiers(eventModifierFlags: flags)
        #expect(roundTrip == original)
        #expect(roundTrip.carbonModifiers == (UInt32(controlKey) | UInt32(optionKey)))
    }

    @Test func validationRules() {
        let bareLetter = GlobalShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: [])
        #expect(bareLetter.isValid == false)

        let shiftOnly = GlobalShortcut(keyCode: UInt32(kVK_ANSI_B), modifiers: [.shift])
        #expect(shiftOnly.isValid == false)

        let modifierKey = GlobalShortcut(keyCode: UInt32(kVK_Command), modifiers: [.command])
        #expect(modifierKey.isValid == false)

        let cmdB = GlobalShortcut(keyCode: UInt32(kVK_ANSI_B), modifiers: [.command])
        #expect(cmdB.isValid == true)

        let fKey = GlobalShortcut(keyCode: UInt32(kVK_F5), modifiers: [])
        #expect(fKey.isValid == true)
    }

    @Test func preferenceCodableRoundTrip() throws {
        let shortcut = GlobalShortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: [.command, .shift])
        let cases: [GlobalShortcutPreference] = [.shortcut(shortcut), .disabled]
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for preference in cases {
            let data = try encoder.encode(preference)
            let decoded = try decoder.decode(GlobalShortcutPreference.self, from: data)
            #expect(decoded == preference)
        }
    }
}