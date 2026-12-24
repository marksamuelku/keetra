import Carbon.HIToolbox
import SwiftUI

private enum HotkeyProblem: Equatable {
  case noModifier
  case neededByEveryApp(KeyCombination)
  case refused(GlobalHotkeys.Refusal, KeyCombination)

  var message: String {
    switch self {
    case .noModifier: "Use at least one of ⌃, ⌥ and ⌘."
    case .neededByEveryApp(let keys): "Every app needs \(keys.label). Choose another."
    case .refused(.usedByKeetra(let other), let keys):
      "\(keys.label) is already the hotkey for “\(other.name)”."
    case .refused(.usedByTheMac, let keys):
      "Your Mac uses \(keys.label). Choose another, or turn it off in System Settings › Keyboard."
    case .refused(.usedByAnotherApp, let keys): "Another app uses \(keys.label). Choose another."
    }
  }
}

/// Changes, clears and puts back the global hotkeys.
struct HotkeySettings: View {
  @Environment(GlobalHotkeys.self) private var hotkeys
  @Environment(\.controlActiveState) private var controlActiveState
  @Environment(\.openURL) private var openURL
  /// The hotkey that gets the next keys.
  @State private var recording: Hotkey?
  /// Outlives `recording` from the mouse-down of a click that ends it to the mouse-up.
  @State private var monitor: Any?
  @State private var failure: (hotkey: Hotkey, problem: HotkeyProblem)?

  var body: some View {
    Form {
      ForEach(Hotkey.allCases, id: \.self) { hotkey in
        HStack(spacing: 16) {
          Text(hotkey.name).font(.bodyText)
          Spacer(minLength: 0)
          controls(for: hotkey)
        }
        if let problem = problem(of: hotkey) {
          HStack(spacing: 16) {
            Label(problem.message, systemImage: "exclamationmark.triangle")
              .font(.bodySmall)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if case .refused(.usedByTheMac, _) = problem {
              Button("Open Keyboard Settings") { openURL(Self.keyboardSettings) }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .fixedSize()
            }
          }
        }
      }
    }
    .settingsForm()
    .onChange(of: controlActiveState) {
      if controlActiveState != .key {
        stopRecording()
      } else if case .refused(.usedByTheMac, _)? = failure?.problem {
        // The person may have turned that shortcut off in System Settings.
        failure = nil
      }
    }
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
      .buttonStyle(ControlButtonStyle(kind: .hotkeyRecorder))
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

  private static let keyboardSettings = URL(
    string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!

  private func problem(of hotkey: Hotkey) -> HotkeyProblem? {
    if let failure, failure.hotkey == hotkey { return failure.problem }
    guard let keys = hotkeys.keys[hotkey] else { return nil }
    if hotkeys.usedByTheMac.contains(hotkey) {
      return .refused(.usedByTheMac, keys)
    }
    if hotkeys.usedByAnotherApp.contains(hotkey) {
      return .refused(.usedByAnotherApp, keys)
    }
    return nil
  }

  private func startRecording(_ hotkey: Hotkey) {
    failure = nil
    recording = hotkey
    hotkeys.recorder = { set($0, for: hotkey) }
    // An Accessibility press on another hotkey sends no mouse-down that ends this one first.
    guard monitor == nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(
      matching: [.keyDown, .leftMouseDown, .leftMouseUp]
    ) { event in
      MainActor.assumeIsolated { handle(event) } ? nil : event
    }
  }

  /// Returns whether the recorder used the event up.
  private func handle(_ event: NSEvent) -> Bool {
    if event.type == .leftMouseDown {
      recording = nil
      hotkeys.recorder = nil
      return false
    }
    if event.type == .leftMouseUp {
      // Only once the click has reached its button: without the advice the rows move up, and the
      // button would no longer be under the pointer.
      DispatchQueue.main.async {
        // The button may have started a new recording, or ended this one itself.
        if recording == nil, monitor != nil { stopRecording() }
      }
      return false
    }
    guard let hotkey = recording else { return false }
    if let keys = KeyCombination(event) {
      if event.isCommandOfEveryApp {
        stopRecording()
        fail(hotkey, .neededByEveryApp(keys))
      } else {
        set(keys, for: hotkey)
      }
    } else if Int(event.keyCode) == kVK_Escape {
      stopRecording()
    } else {
      fail(hotkey, .noModifier)
    }
    return true
  }

  private func set(_ keys: KeyCombination?, for hotkey: Hotkey) {
    stopRecording()
    failure = nil
    let refusal = hotkeys.set(keys, for: hotkey)
    if let refusal, let keys { fail(hotkey, .refused(refusal, keys)) }
  }

  private func fail(_ hotkey: Hotkey, _ problem: HotkeyProblem) {
    failure = (hotkey, problem)
    AccessibilityNotification.Announcement(problem.message).post()
  }

  /// Takes the advice for the keys it waited for away. The reason for a refusal stays: that comes
  /// after the recording has ended.
  private func stopRecording() {
    guard let monitor else { return }
    failure = nil
    NSEvent.removeMonitor(monitor)
    self.monitor = nil
    recording = nil
    hotkeys.recorder = nil
  }
}

extension Hotkey {
  var name: String {
    switch self {
    case .record: "Start or stop recording"
    case .copyLatest: "Copy latest capture"
    case .screenshot: "Take a screenshot"
    case .screenshotInNewCapture: "Screenshot in a new capture"
    case .star: "Star this moment"
    }
  }
}
