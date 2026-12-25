import AppKit
import Carbon.HIToolbox
import SwiftUI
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

  /// With Reduce Motion there is no loop.
  @Test(.enabled(if: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion))
  func aLoopThatIsTurnedOffPressesNothingMore() async throws {
    let view = NSHostingView(rootView: keyboard(isLooping: true))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = view
    window.orderBack(nil)
    defer { window.close() }
    for _ in 0..<500 where try !isControlDown(in: view) {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(try isControlDown(in: view))

    view.rootView = keyboard(isLooping: false)
    // The keys go up.
    try await Task.sleep(for: .milliseconds(400))

    // Longer than the pause before the next round.
    let end = ContinuousClock.now + .seconds(2)
    var wentDown = false
    while ContinuousClock.now < end, !wentDown {
      wentDown = try isControlDown(in: view)
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(!wentDown)
  }

  private func keyboard(isLooping: Bool) -> DrawnKeyboard {
    DrawnKeyboard(
      hotkey: KeyCombination(keyCode: kVK_ANSI_T, modifiers: controlKey | optionKey, key: "T"),
      isLooping: isLooping, presses: 0, names: [:])
  }

  /// Whether the control key, the second in the bottom row, is filled. In light appearance it is nearly
  /// white while it is up.
  private func isControlDown(in view: NSView) throws -> Bool {
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
    // Left of the key's symbol.
    let color = try #require(bitmap.colorAt(x: Int(54 * scale), y: Int(188 * scale)))
    return color.greenComponent < 0.6
  }
}
