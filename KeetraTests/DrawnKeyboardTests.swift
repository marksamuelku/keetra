import Carbon.HIToolbox
import Testing

@testable import Keetra

@MainActor
struct DrawnKeyboardTests {
  @Test(arguments: [
    (kVK_ANSI_T, controlKey | optionKey, [kVK_Control, kVK_Option, kVK_ANSI_T]),
    (kVK_DownArrow, cmdKey | shiftKey, [kVK_Shift, kVK_Command, kVK_DownArrow]),
    // Not on the drawing.
    (kVK_F13, controlKey | optionKey, [kVK_Control, kVK_Option]),
    (kVK_ANSI_Keypad5, cmdKey, [kVK_Command]),
  ])
  func aHotkeyPressesItsModifiersAndThenItsKey(keyCode: Int, modifiers: Int, pressed: [Int]) {
    let hotkey = KeyCombination(keyCode: keyCode, modifiers: modifiers, key: "")

    #expect(DrawnKeyboard.keyCodes(of: hotkey) == pressed)
  }

  @Test func aClearedHotkeyPressesNothing() {
    #expect(DrawnKeyboard.keyCodes(of: nil).isEmpty)
  }
}
