import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import BregdaCore

@Suite struct KeyEventTranslatorTests {
    private let browsersMode: PickerMode = .browsers
    private let profilesMode: PickerMode = .profiles(
        browserID: "com.google.Chrome",
        loadState: .loaded([]),
        filterQuery: ""
    )

    @Test(arguments: [
        (UInt16(kVK_ANSI_1), UInt16(kVK_ANSI_2)),
        (UInt16(kVK_ANSI_Keypad1), UInt16(kVK_ANSI_Keypad2)),
    ])
    func commandDigitLaunchesBrowser(ansiOne: UInt16, ansiTwo: UInt16) {
        let flags = NSEvent.ModifierFlags.command
        #expect(
            KeyEventTranslator.translate(
                keyCode: ansiOne,
                charactersIgnoringModifiers: "1",
                characters: "1",
                modifierFlags: flags,
                mode: browsersMode
            ) == .picker(.launchBrowser(slot: 1))
        )
        #expect(
            KeyEventTranslator.translate(
                keyCode: ansiTwo,
                charactersIgnoringModifiers: "2",
                characters: "2",
                modifierFlags: flags,
                mode: browsersMode
            ) == .picker(.launchBrowser(slot: 2))
        )
    }

    @Test(arguments: [
        (UInt16(kVK_ANSI_1), "1", "1"),
        (UInt16(kVK_ANSI_2), "2", "2"),
        (UInt16(kVK_ANSI_Keypad1), "1", "1"),
        (UInt16(kVK_ANSI_Keypad2), "2", "2"),
        (UInt16(kVK_ANSI_2), "＠", "＠"),
    ])
    func commandShiftDigitOpensProfiles(keyCode: UInt16, ignoring: String, chars: String) {
        let flags: NSEvent.ModifierFlags = [.command, .shift]
        let slot = keyCode == UInt16(kVK_ANSI_1) || keyCode == UInt16(kVK_ANSI_Keypad1) ? 1 : 2
        #expect(
            KeyEventTranslator.translate(
                keyCode: keyCode,
                charactersIgnoringModifiers: ignoring,
                characters: chars,
                modifierFlags: flags,
                mode: browsersMode
            ) == .picker(.openBrowserProfiles(slot: slot))
        )
    }

    @Test func plainDigitInBrowsersModeReturnsNil() {
        let flags = NSEvent.ModifierFlags()
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_1),
                charactersIgnoringModifiers: "1",
                characters: "1",
                modifierFlags: flags,
                mode: browsersMode
            ) == nil
        )
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_2),
                charactersIgnoringModifiers: "2",
                characters: "2",
                modifierFlags: flags,
                mode: browsersMode
            ) == nil
        )
    }

    @Test func plainDigitTwoInProfilesSelectsSlot() {
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_2),
                charactersIgnoringModifiers: "2",
                characters: "2",
                modifierFlags: [],
                mode: profilesMode
            ) == .picker(.selectProfileSlot(2))
        )
    }

    @Test func arrowKeysWithNumericPadFlagsMoveSelection() {
        let arrowFlags: NSEvent.ModifierFlags = [.numericPad, .function]
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_UpArrow),
                charactersIgnoringModifiers: nil,
                characters: nil,
                modifierFlags: arrowFlags,
                mode: profilesMode
            ) == .picker(.moveUp)
        )
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_DownArrow),
                charactersIgnoringModifiers: nil,
                characters: nil,
                modifierFlags: arrowFlags,
                mode: profilesMode
            ) == .picker(.moveDown)
        )
    }

    @Test func commandLetterShortcutsIgnoreShift() {
        let command = NSEvent.ModifierFlags.command
        let commandShift: NSEvent.ModifierFlags = [.command, .shift]

        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_C),
                charactersIgnoringModifiers: "c",
                characters: "c",
                modifierFlags: command,
                mode: browsersMode
            ) == .picker(.copyURL)
        )
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_C),
                charactersIgnoringModifiers: "C",
                characters: "C",
                modifierFlags: commandShift,
                mode: browsersMode
            ) == nil
        )

        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_D),
                charactersIgnoringModifiers: "d",
                characters: "d",
                modifierFlags: command,
                mode: profilesMode
            ) == .picker(.setDefaultProfile)
        )
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_D),
                charactersIgnoringModifiers: "D",
                characters: "D",
                modifierFlags: commandShift,
                mode: profilesMode
            ) == nil
        )

        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_T),
                charactersIgnoringModifiers: "t",
                characters: "t",
                modifierFlags: command,
                mode: browsersMode
            ) == .picker(.toggleCleanURL)
        )
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_T),
                charactersIgnoringModifiers: "T",
                characters: "T",
                modifierFlags: commandShift,
                mode: browsersMode
            ) == nil
        )

        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_Comma),
                charactersIgnoringModifiers: ",",
                characters: ",",
                modifierFlags: command,
                mode: browsersMode
            ) == .openPreferences
        )
        #expect(
            KeyEventTranslator.translate(
                keyCode: UInt16(kVK_ANSI_Comma),
                charactersIgnoringModifiers: "<",
                characters: "<",
                modifierFlags: commandShift,
                mode: browsersMode
            ) == nil
        )
    }
}