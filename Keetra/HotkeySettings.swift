import Carbon.HIToolbox
import SwiftUI

/// Changes, clears and puts back the global hotkeys.
struct HotkeySettings: View {
  @Environment(GlobalHotkeys.self) private var hotkeys
  @Environment(\.controlActiveState) private var controlActiveState
  /// The hotkey that gets the next keys.
  @State private var recording: Hotkey?
  @State private var monitor: Any?
  @State private var failure: (hotkey: Hotkey, message: String)?

  var body: some View {
    Form {
      ForEach(Hotkey.allCases, id: \.self) { hotkey in
        HStack(spacing: 16) {
          Text(hotkey.name).font(.bodyText)
          Spacer(minLength: 0)
          controls(for: hotkey)
        }
        if let problem = problem(of: hotkey) {
          Label(problem, systemImage: "exclamationmark.triangle")
            .font(.bodySmall)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .settingsForm()
    .onChange(of: controlActiveState) { if controlActiveState != .key { stopRecording() } }
    .onDisappear {
      stopRecording()
      failure = nil
    }
  }

  private func controls(for hotkey: Hotkey) -> some View {
    HStack(spacing: 8) {
      if recording != hotkey {
        if hotkeys.keys[hotkey] != hotkey.defaultKeys {
          iconButton(
            "Put back \(hotkey.defaultKeys.label)", systemImage: "arrow.uturn.backward",
            for: hotkey, keys: hotkey.defaultKeys)
        }
        if hotkeys.keys[hotkey] != nil {
          iconButton("Clear hotkey", systemImage: "xmark", for: hotkey, keys: nil)
        }
      }
      // A click on it while it records ends the recording on the way down and starts it again on the
      // way up, so it goes on. Escape cancels.
      Button {
        startRecording(hotkey)
      } label: {
        Group {
          if recording == hotkey {
            Text("Type hotkey…").font(.bodySmall)
          } else if let keys = hotkeys.keys[hotkey] {
            keys.text
          } else {
            Text("Record hotkey").font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
          }
        }
        .frame(minWidth: 88)
      }
      .buttonStyle(CapsuleButtonStyle(kind: .record))
      .overlay {
        if recording == hotkey { Capsule().strokeBorder(Color.accent, lineWidth: 2) }
      }
      .help(recording == hotkey ? "Press Escape to cancel" : "Click to record a new hotkey")
      .accessibilityLabel(
        recording == hotkey
          ? "Type the hotkey for \(hotkey.name)"
          : "Hotkey for \(hotkey.name): \(hotkeys.keys[hotkey]?.label ?? "none")")
    }
  }

  private func iconButton(
    _ title: String, systemImage: String, for hotkey: Hotkey, keys: KeyCombination?
  ) -> some View {
    Button {
      set(keys, for: hotkey)
    } label: {
      Image(systemName: systemImage)
        .accessibilityLabel("\(title) for \(hotkey.name)")
        .frame(width: 28, height: 28)
        .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .help(title)
  }

  private func problem(of hotkey: Hotkey) -> String? {
    if let failure, failure.hotkey == hotkey { return failure.message }
    guard let keys = hotkeys.keys[hotkey] else { return nil }
    if hotkeys.usedByTheMac.contains(hotkey) {
      return GlobalHotkeys.Refusal.usedByTheMac.message(for: keys)
    }
    if hotkeys.usedByAnotherApp.contains(hotkey) {
      return GlobalHotkeys.Refusal.usedByAnotherApp.message(for: keys)
    }
    return nil
  }

  private func startRecording(_ hotkey: Hotkey) {
    failure = nil
    recording = hotkey
    hotkeys.recorder = { set($0, for: hotkey) }
    // An Accessibility press on another hotkey sends no mouse-down that ends this one first.
    guard monitor == nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
      MainActor.assumeIsolated { handle(event) } ? nil : event
    }
  }

  /// Returns whether the recorder used the event up.
  private func handle(_ event: NSEvent) -> Bool {
    guard event.type == .keyDown, let hotkey = recording else {
      stopRecording()
      return false
    }
    if let keys = KeyCombination(event) {
      set(keys, for: hotkey)
    } else if Int(event.keyCode) == kVK_Escape {
      stopRecording()
    } else {
      fail(hotkey, "Use at least two of ⌃, ⌥ and ⌘.")
    }
    return true
  }

  private func set(_ keys: KeyCombination?, for hotkey: Hotkey) {
    stopRecording()
    failure = nil
    let refusal = hotkeys.set(keys, for: hotkey)
    if let refusal, let keys { fail(hotkey, refusal.message(for: keys)) }
  }

  private func fail(_ hotkey: Hotkey, _ message: String) {
    failure = (hotkey, message)
    AccessibilityNotification.Announcement(message).post()
  }

  /// Takes the advice for the keys it waited for away. The reason for a refusal stays: that comes
  /// after the recording has ended.
  private func stopRecording() {
    if recording != nil { failure = nil }
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    recording = nil
    hotkeys.recorder = nil
  }
}

extension Hotkey {
  fileprivate var name: String {
    switch self {
    case .record: "Start or stop recording"
    case .screenshot: "Take a screenshot"
    case .star: "Star this moment"
    }
  }
}

extension GlobalHotkeys.Refusal {
  fileprivate func message(for keys: KeyCombination) -> String {
    switch self {
    case .usedByKeetra(let other): "\(keys.label) is already the hotkey for “\(other.name)”."
    case .usedByTheMac:
      "Your Mac uses \(keys.label). Choose another, or turn it off in System Settings › Keyboard."
    case .usedByAnotherApp: "Another app uses \(keys.label). Choose another."
    }
  }
}
