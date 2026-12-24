import AppKit
import Carbon.HIToolbox
import Observation
import os

/// Registers Keetra's global hotkeys and saves the ones the person changed. Carbon's hotkeys need no
/// permission, and pressing one leaves the app in front where it is
/// (`docs/decisions/0005-hotkeys-and-region-screenshots.md`). Which clashes can be found is in
/// `docs/decisions/0010-exclusive-hotkeys.md`.
@MainActor
@Observable
final class GlobalHotkeys {
  /// Why a hotkey can't have the keys the person chose.
  enum Refusal: Equatable {
    case usedByKeetra(Hotkey)
    case usedByTheMac
    case usedByAnotherApp
  }

  /// A cleared hotkey has none.
  private(set) var keys: [Hotkey: KeyCombination]
  /// The hotkeys that a shortcut turned on in System Settings › Keyboard also uses.
  private(set) var usedByTheMac: [Hotkey] = []
  /// They are tried again until they are free.
  private(set) var usedByAnotherApp: [Hotkey] = []
  /// The hotkeys whose press did something since the Welcome window last started. Record is one of them
  /// after any recording has started, also from the HUD or the menu.
  var used: Set<Hotkey> = []
  /// Counts the presses of Record, also those that couldn't do anything.
  private(set) var recordPresses = 0
  /// While it is set, it gets the keys of a pressed hotkey, and the hotkey does nothing else.
  @ObservationIgnored var recorder: ((KeyCombination) -> Void)?

  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private var registrations: [Hotkey: EventHotKeyRef] = [:]
  @ObservationIgnored private var onPress: (Hotkey) -> Void = { _ in }
  @ObservationIgnored private var onClashChange: () -> Void = {}

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    // A cleared hotkey is saved as JSON's null, and one that was never changed isn't saved.
    let saved = Hotkey.allCases.reduce(into: [Hotkey: KeyCombination?]()) { saved, hotkey in
      if let data = defaults.data(forKey: hotkey.defaultsKey) {
        saved.updateValue(
          try? JSONDecoder().decode(KeyCombination.self, from: data).withVisibleName, forKey: hotkey
        )
      }
    }
    keys = saved.compactMapValues { $0 }
    for hotkey in Hotkey.allCases where saved[hotkey] == nil {
      if keys.values.contains(hotkey.defaultKeys) {
        // The person gave another hotkey these keys before a new version made them this one's default.
        // Saved, or this one would take them at a later launch, once the other has let them go.
        defaults.set(try? JSONEncoder().encode(KeyCombination?.none), forKey: hotkey.defaultsKey)
      } else {
        keys[hotkey] = hotkey.defaultKeys
      }
    }
  }

  /// Registers every hotkey for the life of the app. Call it once, on an instance that lives as long.
  /// `onClashChange` runs each time the hotkeys or the ones in use elsewhere change after that.
  func start(onPress: @escaping (Hotkey) -> Void, onClashChange: @escaping () -> Void) {
    self.onPress = onPress
    self.onClashChange = onClashChange
    var pressed = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let context else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &id)
        let hotkeys = Unmanaged<GlobalHotkeys>.fromOpaque(context).takeUnretainedValue()
        // Carbon delivers application events on the main thread.
        MainActor.assumeIsolated {
          if let hotkey = Hotkey(rawValue: id.id) { hotkeys.press(hotkey) }
        }
        return noErr
      }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), nil)
    usedByTheMac = findUsedByTheMac()
    // The person can come back from turning the Mac's shortcut off in System Settings.
    NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        let used = self.findUsedByTheMac()
        if used != self.usedByTheMac {
          self.usedByTheMac = used
          self.onClashChange()
        }
      }
    }
    usedByAnotherApp = Hotkey.allCases.filter { !register($0) }
    Task {
      // `set` never adds one, so once the list is empty it stays empty.
      while !usedByAnotherApp.isEmpty {
        // Carbon says nothing when the app that holds a hotkey quits or lets it go.
        try? await Task.sleep(for: .seconds(10))
        let stillUsed = usedByAnotherApp.filter { !register($0) }
        if stillUsed != usedByAnotherApp {
          usedByAnotherApp = stillUsed
          onClashChange()
        }
      }
    }
  }

  /// The hotkeys that have keys nothing else uses.
  var working: [Hotkey] { Hotkey.allCases.filter { workingKeys(of: $0) != nil } }

  /// Nil while the hotkey is cleared, or something else uses its keys.
  func workingKeys(of hotkey: Hotkey) -> KeyCombination? {
    usedByTheMac.contains(hotkey) || usedByAnotherApp.contains(hotkey) ? nil : keys[hotkey]
  }

  /// `text` with the hotkey's keys after it, while they work.
  func tooltip(_ text: String, for hotkey: Hotkey) -> String {
    workingKeys(of: hotkey).map { "\(text) (\($0.label))" } ?? text
  }

  func press(_ hotkey: Hotkey) {
    if let recorder, let keys = keys[hotkey] {
      // The keyboard layout may have changed since the name was saved.
      recorder(keys.namedByCurrentLayout)
    } else {
      if hotkey == .record { recordPresses += 1 }
      onPress(hotkey)
    }
  }

  /// Changes a hotkey at once and saves it, or clears it with nil. When it is refused, the hotkey
  /// keeps the keys it has.
  func set(_ newKeys: KeyCombination?, for hotkey: Hotkey) -> Refusal? {
    if newKeys != keys[hotkey] {
      if let newKeys {
        if let other = Hotkey.allCases.first(where: { keys[$0] == newKeys }) {
          return .usedByKeetra(other)
        }
        if newKeys.isUsed(by: Self.systemShortcuts()) { return .usedByTheMac }
        guard register(newKeys, for: hotkey) else { return .usedByAnotherApp }
      } else if let registration = registrations.removeValue(forKey: hotkey) {
        UnregisterEventHotKey(registration)
      }
      usedByAnotherApp.removeAll { $0 == hotkey }
    }
    // Also for the same keys: their name differs when the keyboard layout has changed.
    keys[hotkey] = newKeys
    if newKeys == hotkey.defaultKeys, newKeys?.key == hotkey.defaultKeys.key {
      defaults.removeObject(forKey: hotkey.defaultsKey)
    } else {
      defaults.set(try? JSONEncoder().encode(newKeys), forKey: hotkey.defaultsKey)
    }
    usedByTheMac = findUsedByTheMac()
    onClashChange()
    return nil
  }

  /// Returns false when another app holds the hotkey's keys. A cleared one has nothing to register.
  private func register(_ hotkey: Hotkey) -> Bool {
    keys[hotkey].map { register($0, for: hotkey) } ?? true
  }

  /// Takes the place of the hotkey's earlier registration, which stays when this returns false.
  private func register(_ keys: KeyCombination, for hotkey: Hotkey) -> Bool {
    var registration: EventHotKeyRef?
    // Without the exclusive option, registering a hotkey that another app holds succeeds.
    let status = RegisterEventHotKey(
      UInt32(keys.keyCode), UInt32(keys.modifiers),
      EventHotKeyID(signature: OSType(0x4B45_4554), id: hotkey.rawValue),
      GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &registration)
    guard status == noErr, let registration else {
      Logger(subsystem: "dev.marksamuelku.Keetra", category: "hotkeys")
        .info("Couldn't register \(keys.label, privacy: .public): \(status)")
      return false
    }
    if let earlier = registrations.updateValue(registration, forKey: hotkey) {
      UnregisterEventHotKey(earlier)
    }
    return true
  }

  private func findUsedByTheMac() -> [Hotkey] {
    let shortcuts = Self.systemShortcuts()
    return Hotkey.allCases.filter { keys[$0]?.isUsed(by: shortcuts) == true }
  }

  private static func systemShortcuts() -> [[String: Any]] {
    var shortcuts: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&shortcuts) == noErr else { return [] }
    return shortcuts?.takeRetainedValue() as? [[String: Any]] ?? []
  }
}

extension Hotkey {
  fileprivate var defaultsKey: String {
    switch self {
    case .record: "hotkey.record"
    case .copyLatest: "hotkey.copyLatest"
    case .screenshot: "hotkey.screenshot"
    case .screenshotInNewCapture: "hotkey.screenshotInNewCapture"
    case .star: "hotkey.star"
    }
  }
}
