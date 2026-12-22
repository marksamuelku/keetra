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
    (NSEvent.ModifierFlags.command.rawValue, kVK_ANSI_K, nil),
    (NSEvent.ModifierFlags([.command, .shift]).rawValue, kVK_ANSI_K, nil),
    (NSEvent.ModifierFlags([.command, .control]).rawValue, kVK_ANSI_K, "⌃⌘K"),
    (NSEvent.ModifierFlags([.command, .option, .shift]).rawValue, kVK_Space, "⌥⇧⌘Space"),
  ])
  func aHotkeyNeedsTwoOfControlOptionAndCommand(
    modifiers: UInt, keyCode: Int, label: String?
  ) throws {
    let event = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: modifiers),
        timestamp: 0, windowNumber: 0, context: nil, characters: "k",
        charactersIgnoringModifiers: "k", isARepeat: false, keyCode: UInt16(keyCode)))

    #expect(KeyCombination(event)?.label == label)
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
}
