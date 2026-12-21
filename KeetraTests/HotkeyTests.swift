import Carbon.HIToolbox
import Testing

@testable import Keetra

struct HotkeyTests {
  @Test(arguments: [
    (true, controlKey | optionKey, [Hotkey.record]),
    // The flag for arrow and function keys.
    (true, controlKey | optionKey | 0x20000, [.record]),
    (false, controlKey | optionKey, []),
    (true, controlKey | optionKey | shiftKey, []),
  ])
  func aShortcutTurnedOnWithTheSameKeysClashes(isEnabled: Bool, modifiers: Int, clashes: [Hotkey]) {
    let shortcut: [String: Any] = [
      kHISymbolicHotKeyEnabled: isEnabled, kHISymbolicHotKeyCode: kVK_ANSI_T,
      kHISymbolicHotKeyModifiers: modifiers,
    ]
    #expect(Hotkey.clashes(with: [shortcut]) == clashes)
  }
}
