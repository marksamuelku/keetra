import Carbon.HIToolbox

/// Keetra's global hotkeys. Carbon's hotkeys need no permission, and pressing one leaves the app in
/// front where it is (`docs/decisions/0005-hotkeys-and-region-screenshots.md`). Only a clash with the
/// Mac's own shortcuts can be found (`docs/decisions/0006-hotkey-clashes-with-system-shortcuts.md`).
enum Hotkey: UInt32, CaseIterable {
  case record = 1
  case screenshot
  case star

  var label: String {
    switch self {
    case .record: "⌃⌥T"
    case .screenshot: "⌃⌥S"
    case .star: "⌃⌥B"
    }
  }

  private var keyCode: Int {
    switch self {
    case .record: kVK_ANSI_T
    case .screenshot: kVK_ANSI_S
    case .star: kVK_ANSI_B
    }
  }

  @MainActor private static var action: ((Hotkey) -> Void)?

  /// Registers every hotkey for the life of the app. Call it once.
  @MainActor static func register(_ action: @escaping @MainActor (Hotkey) -> Void) {
    Self.action = action
    var pressed = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        var id = EventHotKeyID()
        GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &id)
        // Carbon delivers application events on the main thread.
        MainActor.assumeIsolated {
          if let hotkey = Hotkey(rawValue: id.id) { Hotkey.action?(hotkey) }
        }
        return noErr
      }, 1, &pressed, nil, nil)
    for hotkey in allCases {
      var reference: EventHotKeyRef?
      RegisterEventHotKey(
        UInt32(hotkey.keyCode), UInt32(controlKey | optionKey),
        EventHotKeyID(signature: OSType(0x4B45_4554), id: hotkey.rawValue),
        GetApplicationEventTarget(), 0, &reference)
    }
  }

  /// The hotkeys that a shortcut turned on in System Settings › Keyboard also uses.
  static func usedByTheMac() -> [Hotkey] {
    var shortcuts: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&shortcuts) == noErr,
      let shortcuts = shortcuts?.takeRetainedValue() as? [[String: Any]]
    else { return [] }
    return clashes(with: shortcuts)
  }

  /// `shortcuts` is in the form `CopySymbolicHotKeys` gives.
  static func clashes(with shortcuts: [[String: Any]]) -> [Hotkey] {
    // Some shortcuts also carry flags that aren't keys, such as the one for arrow and function keys.
    let keys = cmdKey | shiftKey | optionKey | controlKey
    return allCases.filter { hotkey in
      shortcuts.contains { shortcut in
        shortcut[kHISymbolicHotKeyEnabled] as? Bool == true
          && shortcut[kHISymbolicHotKeyCode] as? Int == hotkey.keyCode
          && (shortcut[kHISymbolicHotKeyModifiers] as? Int).map { $0 & keys }
            == controlKey | optionKey
      }
    }
  }
}
