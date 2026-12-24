import AppKit
import Carbon.HIToolbox
import SwiftUI

/// What a global hotkey does. `GlobalHotkeys` holds the keys each one has now.
enum Hotkey: UInt32, CaseIterable {
  case record = 1
  case copyLatest
  case screenshot
  case screenshotInNewCapture
  case star

  var defaultKeys: KeyCombination {
    let (keyCode, key) =
      switch self {
      case .record: (kVK_ANSI_T, "T")
      case .copyLatest: (kVK_ANSI_C, "C")
      case .screenshot: (kVK_ANSI_S, "S")
      case .screenshotInNewCapture: (kVK_ANSI_N, "N")
      case .star: (kVK_ANSI_B, "B")
      }
    // The letters are those of a US keyboard.
    return KeyCombination(keyCode: keyCode, modifiers: controlKey | optionKey, key: key)
      .namedByCurrentLayout
  }
}

/// The keys of a hotkey, as Carbon's key code and modifier mask.
struct KeyCombination: Codable, Equatable {
  let keyCode: Int
  let modifiers: Int
  /// The key's name when it was recorded: the key code doesn't say which character the keyboard
  /// layout puts there.
  let key: String

  init(keyCode: Int, modifiers: Int, key: String) {
    self.keyCode = keyCode
    self.modifiers = modifiers
    self.key = key
  }

  /// Nil without ⌃, ⌥ or ⌘: ⇧ alone or no modifier is typing, which a global hotkey would take from
  /// every app.
  init?(_ event: NSEvent) {
    guard !event.modifierFlags.isDisjoint(with: [.control, .option, .command]) else { return nil }
    keyCode = Int(event.keyCode)
    modifiers = Self.symbols.reduce(0) { mask, modifier in
      event.modifierFlags.contains(modifier.flag) ? mask | modifier.carbon : mask
    }
    let character = event.characters(byApplyingModifiers: []) ?? ""
    if let name = Self.keyNames[keyCode] {
      key = name
    } else if Self.drawsNothing(character) {
      // A key that only adds an accent to the next one can have no character of its own, and the menu
      // key of a PC keyboard has one that draws nothing.
      key = "Key \(keyCode)"
    } else if (kVK_ANSI_KeypadDecimal...kVK_ANSI_Keypad9).contains(keyCode) {
      // Or it reads like the same digit in the main row, which is another hotkey.
      key = "Keypad \(character)"
    } else {
      key = character.uppercased()
    }
  }

  /// Keetra 0.1.1 and older saved a character that draws nothing for some keys, such as Help.
  var withVisibleName: KeyCombination { Self.drawsNothing(key) ? namedByCurrentLayout : self }

  private static func drawsNothing(_ character: String) -> Bool {
    character.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control }
  }

  var namedByCurrentLayout: KeyCombination {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true)
    event?.flags = Self.symbols.reduce(into: []) { flags, modifier in
      if modifiers & modifier.carbon != 0 {
        flags.insert(CGEventFlags(rawValue: UInt64(modifier.flag.rawValue)))
      }
    }
    return event.flatMap(NSEvent.init(cgEvent:)).flatMap(KeyCombination.init) ?? self
  }

  var label: String { modifierSymbols + key }

  /// The label in the system's mono. That font draws ⌥, ⇧ and ⌘ so wide that they touch without extra space.
  var text: Text {
    Text("\(Text(modifierSymbols).tracking(2))\(Text(key))").font(.keys)
  }

  private var modifierSymbols: String {
    Self.symbols.filter { modifiers & $0.carbon != 0 }.map(\.symbol).joined()
  }

  /// Whether a shortcut that is turned on has the same keys. `shortcuts` is in the form
  /// `CopySymbolicHotKeys` gives.
  func isUsed(by shortcuts: [[String: Any]]) -> Bool {
    // Some shortcuts also carry flags that aren't keys, such as the one for arrow and function keys.
    let keys = cmdKey | shiftKey | optionKey | controlKey
    return shortcuts.contains { shortcut in
      shortcut[kHISymbolicHotKeyEnabled] as? Bool == true
        && shortcut[kHISymbolicHotKeyCode] as? Int == keyCode
        && (shortcut[kHISymbolicHotKeyModifiers] as? Int).map { $0 & keys } == modifiers
    }
  }

  // The name is only a label: the same key is one combination on any keyboard layout.
  static func == (lhs: KeyCombination, rhs: KeyCombination) -> Bool {
    lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers
  }

  /// In the order macOS menus show them.
  private static let symbols: [(flag: NSEvent.ModifierFlags, carbon: Int, symbol: String)] = [
    (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"),
    (.command, cmdKey, "⌘"),
  ]

  /// Keys whose character is blank or has no glyph.
  private static let keyNames = [
    kVK_Space: "Space", kVK_Escape: "⎋", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌅",
    kVK_ANSI_KeypadClear: "⌧", kVK_Tab: "⇥",
    kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→",
    kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞",
    kVK_PageDown: "⇟", kVK_Help: "Help", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
    kVK_F5: "F5",
    kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11",
    kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16",
    kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
  ]
}

extension NSEvent {
  /// Whether it is ⌘ alone with the key of a command that every app has, such as ⌘C.
  var isCommandOfEveryApp: Bool {
    // With ⌘ held, `characters` has the letter that apps match. Without it, a Russian layout types
    // "с" on the key of ⌘C.
    modifierFlags.intersection([.control, .option, .shift, .command]) == .command
      && ["q", "w", "c", "v", "x", "z", "a"].contains(characters?.lowercased())
  }
}
