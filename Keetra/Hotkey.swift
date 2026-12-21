import Carbon.HIToolbox
import os

/// Keetra's global hotkeys. Carbon's hotkeys need no permission, and pressing one leaves the app in
/// front where it is (`docs/decisions/0005-hotkeys-and-region-screenshots.md`). Which clashes can be
/// found is in `docs/decisions/0010-exclusive-hotkeys.md`.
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

  /// Registers every hotkey for the life of the app. Call it once. Returns the hotkeys another app
  /// holds. They are tried again until they are free, and `onRelease` gets the ones still held each
  /// time that changes.
  @MainActor static func register(
    _ action: @escaping @MainActor (Hotkey) -> Void,
    onRelease: @escaping @MainActor ([Hotkey]) -> Void
  ) -> [Hotkey] {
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
    let heldAtLaunch = allCases.filter { !$0.register() }
    Task {
      var held = heldAtLaunch
      while !held.isEmpty {
        // Carbon says nothing when the app that holds a hotkey quits or lets it go.
        try? await Task.sleep(for: .seconds(10))
        let stillHeld = held.filter { !$0.register() }
        if stillHeld != held { onRelease(stillHeld) }
        held = stillHeld
      }
    }
    return heldAtLaunch
  }

  /// Returns false when another app holds the hotkey.
  private func register() -> Bool {
    var reference: EventHotKeyRef?
    // Without the exclusive option, registering a hotkey that another app holds succeeds.
    let status = RegisterEventHotKey(
      UInt32(keyCode), UInt32(controlKey | optionKey),
      EventHotKeyID(signature: OSType(0x4B45_4554), id: rawValue),
      GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
    if status != noErr {
      Logger(subsystem: "dev.marksamuelku.Keetra", category: "hotkeys")
        .info("Couldn't register \(label, privacy: .public): \(status)")
    }
    return status == noErr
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
