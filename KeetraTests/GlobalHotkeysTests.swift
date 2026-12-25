import Carbon.HIToolbox
import Foundation
import Testing

@testable import Keetra

/// These register for real, so they use keys that nobody has as a hotkey, and never Keetra's defaults.
@MainActor
@Suite(.serialized)
struct GlobalHotkeysTests {
  private let suite = "GlobalHotkeysTests"
  private let defaults: UserDefaults
  private let first = KeyCombination(
    keyCode: kVK_F19, modifiers: controlKey | optionKey | cmdKey | shiftKey, key: "F19")
  private let second = KeyCombination(
    keyCode: kVK_F20, modifiers: controlKey | optionKey | cmdKey | shiftKey, key: "F20")

  init() throws {
    defaults = try #require(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
  }

  @Test func changedAndClearedHotkeysSurviveARelaunch() {
    let hotkeys = GlobalHotkeys(defaults: defaults)
    defer { clear(hotkeys) }

    #expect(hotkeys.set(first, for: .record) == nil)
    #expect(hotkeys.set(nil, for: .star) == nil)

    let relaunched = GlobalHotkeys(defaults: defaults)
    #expect(relaunched.keys[.record]?.label == first.label)
    #expect(relaunched.keys[.screenshot] == Hotkey.screenshot.defaultKeys)
    #expect(relaunched.keys[.star] == nil)
  }

  @Test func aNewDefaultDoesNotTakeKeysThePersonGaveAnotherHotkey() throws {
    // As 0.1.4 saved it, when no other hotkey had these keys.
    defaults.set(
      try JSONEncoder().encode(Hotkey.copyLatest.defaultKeys), forKey: "hotkey.star")

    let hotkeys = GlobalHotkeys(defaults: defaults)
    #expect(hotkeys.keys[.star] == Hotkey.copyLatest.defaultKeys)
    #expect(hotkeys.keys[.copyLatest] == nil)
    #expect(hotkeys.keys[.screenshotInNewCapture] == Hotkey.screenshotInNewCapture.defaultKeys)

    // It stays cleared once the keys are free again.
    #expect(hotkeys.set(nil, for: .star) == nil)
    #expect(GlobalHotkeys(defaults: defaults).keys[.copyLatest] == nil)
  }

  @Test(arguments: [
    (kVK_Help, "\u{5}", "Help"), (110, "\u{10}", "Key 110"), (kVK_ANSI_T, "Б", "Б"),
  ])
  func aSavedKeyThatDrawsNothingGetsAName(keyCode: Int, saved: String, name: String) throws {
    let keys = KeyCombination(keyCode: keyCode, modifiers: controlKey | optionKey, key: saved)
    defaults.set(try JSONEncoder().encode(keys), forKey: "hotkey.record")

    #expect(GlobalHotkeys(defaults: defaults).keys[.record]?.label == "⌃⌥\(name)")
  }

  @Test func aClearedHotkeyIsNotWorking() {
    let hotkeys = GlobalHotkeys(defaults: defaults)
    defer { clear(hotkeys) }
    // The Mac's own shortcuts can use the default ones.
    #expect(hotkeys.set(first, for: .record) == nil)
    #expect(hotkeys.set(second, for: .screenshot) == nil)

    for hotkey in [Hotkey.copyLatest, .screenshotInNewCapture, .star] {
      #expect(hotkeys.set(nil, for: hotkey) == nil)
    }

    #expect(hotkeys.working == [.record, .screenshot])
  }

  @Test func keysOfAnotherKeetraHotkeyAreRefused() {
    let hotkeys = GlobalHotkeys(defaults: defaults)
    defer { clear(hotkeys) }
    #expect(hotkeys.set(first, for: .record) == nil)

    #expect(hotkeys.set(first, for: .star) == .usedByKeetra(.record))

    #expect(hotkeys.keys[.star] == Hotkey.star.defaultKeys)
  }

  @Test func keysRegisteredElsewhereAreRefusedAndTheOldOnesStayRegistered() throws {
    let other = try #require(register(second))
    let hotkeys = GlobalHotkeys(defaults: defaults)
    defer { clear(hotkeys) }
    #expect(hotkeys.set(first, for: .record) == nil)

    #expect(hotkeys.set(second, for: .record) == .usedByAnotherApp)

    #expect(hotkeys.keys[.record] == first)
    #expect(register(first) == nil)

    UnregisterEventHotKey(other)
    #expect(hotkeys.set(second, for: .record) == nil)
    let freed = try #require(register(first))
    UnregisterEventHotKey(freed)
  }

  /// On Dvorak, the key that is T on a US keyboard types Y.
  @Test func theSameKeysWithAnotherNameSurviveARelaunch() {
    let dvorak = KeyCombination(
      keyCode: kVK_ANSI_T, modifiers: controlKey | optionKey, key: "Y")
    let hotkeys = GlobalHotkeys(defaults: defaults)
    defer { clear(hotkeys) }

    #expect(hotkeys.set(dvorak, for: .record) == nil)

    #expect(hotkeys.keys[.record]?.label == "⌃⌥Y")
    #expect(GlobalHotkeys(defaults: defaults).keys[.record]?.label == "⌃⌥Y")
  }

  @Test func aPressGoesToTheRecorderInPlaceOfTheAction() {
    let hotkeys = GlobalHotkeys(defaults: defaults)
    var recorded: KeyCombination?
    hotkeys.recorder = { recorded = $0 }

    hotkeys.press(.star)

    #expect(recorded == Hotkey.star.defaultKeys)
  }

  @Test func aPressGivesTheRecorderTheNameInTheCurrentLayout() {
    let hotkeys = GlobalHotkeys(defaults: defaults)
    defer { clear(hotkeys) }
    let renamed = KeyCombination(keyCode: first.keyCode, modifiers: first.modifiers, key: "Old")
    #expect(hotkeys.set(renamed, for: .record) == nil)
    hotkeys.recorder = { _ = hotkeys.set($0, for: .record) }

    hotkeys.press(.record)

    #expect(hotkeys.keys[.record]?.label == first.label)
  }

  @Test func countsThePressesOfRecordThatTheRecorderDoesNotTake() {
    let hotkeys = GlobalHotkeys(defaults: defaults)

    hotkeys.press(.record)
    hotkeys.press(.star)
    hotkeys.recorder = { _ in }
    hotkeys.press(.record)

    #expect(hotkeys.recordPresses == 1)
  }

  /// Fails the way it does while another app holds the keys.
  private func register(_ keys: KeyCombination) -> EventHotKeyRef? {
    var registration: EventHotKeyRef?
    RegisterEventHotKey(
      UInt32(keys.keyCode), UInt32(keys.modifiers), EventHotKeyID(signature: 0, id: 0),
      GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &registration)
    return registration
  }

  private func clear(_ hotkeys: GlobalHotkeys) {
    for hotkey in Hotkey.allCases { _ = hotkeys.set(nil, for: hotkey) }
    defaults.removePersistentDomain(forName: suite)
  }
}
