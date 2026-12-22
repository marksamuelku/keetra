import AppKit
import Carbon.HIToolbox
import Testing

@testable import Keetra

struct HotkeyTests {
  @Test(arguments: [
    (true, controlKey | optionKey, true),
    // The flag for arrow and function keys.
    (true, controlKey | optionKey | 0x20000, true),
    (false, controlKey | optionKey, false),
    (true, controlKey | optionKey | shiftKey, false),
  ])
  func aShortcutTurnedOnWithTheSameKeysClashes(isEnabled: Bool, modifiers: Int, clashes: Bool) {
    let shortcut: [String: Any] = [
      kHISymbolicHotKeyEnabled: isEnabled, kHISymbolicHotKeyCode: kVK_ANSI_T,
      kHISymbolicHotKeyModifiers: modifiers,
    ]
    #expect(Hotkey.record.defaultKeys.isUsed(by: [shortcut]) == clashes)
  }

  // Raw flags, because test arguments must be Sendable.
  @Test(arguments: [
    (0, kVK_ANSI_K, nil),
    (NSEvent.ModifierFlags.shift.rawValue, kVK_ANSI_K, nil),
    (NSEvent.ModifierFlags.command.rawValue, kVK_ANSI_Period, "⌘."),
    (NSEvent.ModifierFlags([.command, .control]).rawValue, kVK_ANSI_K, "⌃⌘K"),
    (NSEvent.ModifierFlags([.command, .option, .shift]).rawValue, kVK_Space, "⌥⇧⌘Space"),
  ])
  func aHotkeyNeedsOneOfControlOptionAndCommand(
    modifiers: UInt, keyCode: Int, label: String?
  ) throws {
    let event = try keyDown(modifiers: modifiers, characters: "k", keyCode: keyCode)

    #expect(KeyCombination(event)?.label == label)
  }

  @Test(arguments: ["q", "w", "c", "v", "x", "z", "a"])
  func everyAppNeedsCommandWithThisLetter(letter: String) throws {
    // The letter decides, on whichever key the layout has it.
    let event = try keyDown(
      modifiers: NSEvent.ModifierFlags.command.rawValue, characters: letter, keyCode: kVK_ANSI_I)

    #expect(event.isCommandOfEveryApp)
  }

  @Test(arguments: [
    // Some layouts give a capital with Caps Lock on.
    (NSEvent.ModifierFlags([.command, .capsLock]).rawValue, "C", kVK_ANSI_C, true),
    // On Dvorak, the key that is C on a US keyboard types J.
    (NSEvent.ModifierFlags.command.rawValue, "j", kVK_ANSI_C, false),
    (NSEvent.ModifierFlags.command.rawValue, ".", kVK_ANSI_Period, false),
    (NSEvent.ModifierFlags([.command, .shift]).rawValue, "c", kVK_ANSI_C, false),
    (NSEvent.ModifierFlags.control.rawValue, "c", kVK_ANSI_C, false),
  ])
  func onlyCommandAloneWithThoseLettersIsNeeded(
    modifiers: UInt, characters: String, keyCode: Int, isNeeded: Bool
  ) throws {
    let event = try keyDown(modifiers: modifiers, characters: characters, keyCode: keyCode)

    #expect(event.isCommandOfEveryApp == isNeeded)
  }

  @Test(arguments: [
    (kVK_ANSI_0, "⌃⌥0"), (kVK_ANSI_Keypad0, "⌃⌥Keypad 0"),
    // Insert on a PC keyboard. macOS gives it and the menu key a character that draws nothing.
    (kVK_Help, "⌃⌥Help"), (kVK_ContextualMenu, "⌃⌥Key 110"),
  ])
  func everyKeyHasAReadableNameOfItsOwn(keyCode: Int, label: String) throws {
    let event = try #require(
      CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true))
    event.flags = [.maskControl, .maskAlternate]

    #expect(KeyCombination(try #require(NSEvent(cgEvent: event)))?.label == label)
  }

  private func keyDown(modifiers: UInt, characters: String, keyCode: Int) throws -> NSEvent {
    try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: modifiers),
        timestamp: 0, windowNumber: 0, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(keyCode)))
  }
}
