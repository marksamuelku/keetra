import Carbon.HIToolbox

/// Keetra's global hotkeys. Carbon's hotkeys need no permission, and pressing one leaves the app in
/// front where it is (`docs/decisions/0005-hotkeys-and-region-screenshots.md`).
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

  /// Registers every hotkey for the life of the app, and returns the ones another app already holds.
  /// Call it once.
  @MainActor static func register(_ action: @escaping @MainActor (Hotkey) -> Void) -> [Hotkey] {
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
    return allCases.filter { hotkey in
      var reference: EventHotKeyRef?
      return RegisterEventHotKey(
        UInt32(hotkey.keyCode), UInt32(controlKey | optionKey),
        EventHotKeyID(signature: OSType(0x4B45_4554), id: hotkey.rawValue),
        GetApplicationEventTarget(), 0, &reference) != noErr
    }
  }
}
