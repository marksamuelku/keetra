import Carbon.HIToolbox
import SwiftUI

enum WelcomeStep: Int, CaseIterable {
  case welcome = 1
  case permissions
  case parakeet
  case recordHotkey
  case tryIt

  fileprivate var primaryTitle: String {
    switch self {
    case .welcome: "Get Started"
    case .permissions, .parakeet, .recordHotkey: "Continue"
    case .tryIt: "Done"
    }
  }
}

/// The Welcome to Keetra window. On a first launch it is the only one, and the main window opens when
/// it closes. From Help it opens over the main window.
struct WelcomeView: View {
  static let completedKey = "welcomeCompleted"

  /// An unreadable captures folder may hold captures, so its owner isn't taken for a new person.
  nonisolated static func opensAtLaunch(isCompleted: Bool, store: CaptureStore) -> Bool {
    !isCompleted && (try? store.hasCaptures()) == false
  }

  let model: CaptureModel
  /// Counts Help › Welcome to Keetra, which starts the window over even while it is open.
  let starts: Int
  @Environment(GlobalHotkeys.self) private var hotkeys
  @Environment(\.dismissWindow) private var dismissWindow
  @State private var step = WelcomeStep.welcome

  var body: some View {
    VStack(spacing: 0) {
      header
      Group {
        switch step {
        case .welcome: IntroStep()
        case .permissions: PermissionsStep()
        case .parakeet: ParakeetStep(model: model)
        case .recordHotkey: RecordHotkeyStep(model: model)
        case .tryIt: TryItStep(model: model)
        }
      }
      // The keyboard's background goes from edge to edge.
      .padding(.horizontal, step == .recordHotkey ? 0 : 48)
      .padding(.top, step == .recordHotkey ? 0 : 24)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      footer
    }
    // Under the hidden title bar, so the header shares its row with the window buttons.
    .frame(maxHeight: .infinity)
    .ignoresSafeArea(.container, edges: .top)
    // The window adds the title bar's 32 pt to this, for 540 pt in all.
    .frame(width: 720, height: 508)
    .background(Color.surfaceCard, ignoresSafeAreaEdges: .all)
    .foregroundStyle(Color.onSurface)
    .tint(Color.accent)
    // The window's state outlives a close, and opening an open window doesn't run onAppear.
    .onAppear(perform: restart)
    .onChange(of: starts, restart)
    .onChange(of: model.isRecording) {
      if model.isRecording { hotkeys.used.insert(.record) }
    }
    .onDisappear {
      // Or the closed window's Permissions screen would go on reading the permissions every second.
      show(.welcome)
      model.isWelcomeBeforeParakeet = false
    }
  }

  private func show(_ step: WelcomeStep) {
    self.step = step
    model.isWelcomeBeforeParakeet = step.rawValue < WelcomeStep.parakeet.rawValue
  }

  private func restart() {
    show(.welcome)
    hotkeys.used = model.isRecording ? [.record] : []
  }

  private func close() { dismissWindow(id: "welcome") }

  private var header: some View {
    VStack(spacing: 8) {
      // Stands in for the hidden title bar's title. VoiceOver reads the window's own.
      Text("Welcome to Keetra").font(.titleText).accessibilityHidden(true)
      HStack(spacing: 8) {
        ForEach(WelcomeStep.allCases, id: \.self) { dot in
          Circle()
            .fill(dot == step ? Color.onSurface : Color.outlineStrong)
            .frame(width: 7, height: 7)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Step \(step.rawValue) of \(WelcomeStep.allCases.count)")
    }
    .frame(maxWidth: .infinity)
    .overlay(alignment: .topTrailing) {
      Button(action: close) { Text("Skip").foregroundStyle(Color.onSurfaceMuted) }
        .buttonStyle(ControlButtonStyle(kind: .toolbar))
        // Its text stays in line with the title.
        .padding(.top, -6)
        .padding(.trailing, -8)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .contentShape(.rect)
    .gesture(WindowDragGesture())
  }

  private var footer: some View {
    HStack(spacing: 8) {
      Spacer()
      if let previous = WelcomeStep(rawValue: step.rawValue - 1) {
        Button("Back") { show(previous) }.buttonStyle(ControlButtonStyle(kind: .secondary))
      }
      if isWaitingForModel {
        Button(
          model.speech.status == .failed ? "Open Keetra" : "Open Keetra while downloading",
          action: close
        )
        .buttonStyle(ControlButtonStyle(kind: .secondary))
      }
      Button(step.primaryTitle) {
        if let next = WelcomeStep(rawValue: step.rawValue + 1) { show(next) } else { close() }
      }
      .disabled(isWaitingForModel)
      .buttonStyle(ControlButtonStyle(kind: .primary))
      .keyboardShortcut(.defaultAction)
    }
    .padding(.horizontal, 24)
    .frame(height: 64)
  }

  private var isWaitingForModel: Bool { step == .parakeet && !model.speech.status.isUsable }
}

private struct IntroStep: View {
  var body: some View {
    VStack(spacing: 24) {
      Image("KeetraMark")
        .resizable()
        .frame(width: 90, height: 90)
        .foregroundStyle(Color.accent)
        .accessibilityHidden(true)
      StepTitle(
        title: "Give your coding agent the full picture",
        text: "Say it, show it, then paste it into Claude Code or Cursor.")
      ExampleCapture()
    }
  }
}

/// Looks like the timeline, with made-up content.
private struct ExampleCapture: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      row(time: 4) {
        Text("When I save an invoice, the total goes back to zero.").font(.bodyText)
      }
      row(time: 9) {
        HStack(spacing: 16) {
          screenshot
          Label("Screenshot", systemImage: "photo")
            .font(.actionText)
            .foregroundStyle(Color.onSurfaceMuted)
        }
      }
      row(time: 15) {
        VStack(alignment: .leading, spacing: 4) {
          Label("Typed note", systemImage: "square.and.pencil")
            .font(.actionText)
            .foregroundStyle(Color.accent)
          Text("Only for invoices with a discount.").font(.bodyText)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceNote, in: .rect(cornerRadius: Radius.control))
      }
    }
    .padding(.vertical, 12)
    .padding(.horizontal, 16)
    .frame(width: 520)
    .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(Color.outline) }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Example of a capture: a line of transcript, a screenshot and a typed note")
  }

  private func row(time: TimeInterval, @ViewBuilder content: () -> some View) -> some View {
    HStack(spacing: 0) {
      Text(time.timestamp)
        .font(.mono)
        .foregroundStyle(Color.onSurfaceMuted)
        .frame(width: 64, alignment: .leading)
      content()
    }
  }

  private var screenshot: some View {
    VStack(alignment: .leading, spacing: 5) {
      Capsule().fill(Color.outlineStrong).frame(width: 32, height: 4)
      Capsule().fill(Color.outline).frame(height: 4)
      HStack {
        Text("Total")
        Spacer(minLength: 0)
        Text("$0.00")
      }
      .font(.monoSmall)
    }
    .padding(8)
    .frame(width: 104, height: 52)
    .background(Color.surface, in: .rect(cornerRadius: Radius.medium))
    .overlay { RoundedRectangle(cornerRadius: Radius.medium).strokeBorder(Color.outline) }
  }
}

private struct PermissionsStep: View {
  var body: some View {
    VStack(spacing: 24) {
      StepTitle(
        title: "Two permissions help", text: "Both are optional. You can allow them later.")
      // A grant can come from macOS's dialog, System Settings or a hotkey, and macOS reports none
      // of them.
      TimelineView(.periodic(from: .now, by: 1)) { _ in
        RowBox {
          PermissionRow(
            permission: .microphone, symbol: "mic", reason: "Turns what you say into text.",
            isGranted: Permission.microphone.isGranted, canAsk: Permission.microphone.canAsk)
          Rectangle().fill(Color.outline).frame(height: 1)
          PermissionRow(
            permission: .screenRecording, symbol: "camera.viewfinder",
            reason: "Adds your screenshots.",
            isGranted: Permission.screenRecording.isGranted,
            canAsk: Permission.screenRecording.canAsk)
        }
      }
      Text("Your audio stays on this Mac and is never saved.")
        .font(.bodySmall)
        .foregroundStyle(Color.onSurfaceMuted)
    }
  }
}

private struct PermissionRow: View {
  let permission: Permission
  let symbol: String
  let reason: String
  let isGranted: Bool
  let canAsk: Bool

  var body: some View {
    HStack(spacing: 16) {
      Image(systemName: symbol)
        .font(.system(size: 18))
        .foregroundStyle(Color.accent)
        .frame(width: 24)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(permission.name).font(.titleText)
        Text(reason).font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
      }
      Spacer(minLength: 0)
      if isGranted {
        Label("Granted", systemImage: "checkmark.circle")
          .font(.titleText)
          .foregroundStyle(Color.accent)
      } else if canAsk {
        Button("Allow \(permission.name)") {
          Task { _ = await SystemMicrophone().requestAccess() }
        }
        .buttonStyle(ControlButtonStyle(kind: .secondary))
      } else {
        Button("Open \(permission.name) Settings", action: permission.openSettings)
          .buttonStyle(ControlButtonStyle(kind: .secondary))
          .fixedSize()
      }
    }
    .frame(minHeight: 64)
  }
}

private struct ParakeetStep: View {
  let model: CaptureModel

  var body: some View {
    VStack(spacing: 24) {
      StepTitle(
        title: "Get Parakeet",
        text: "Parakeet turns your voice into text, on this Mac. English only.")
      if model.speech.status.isUsable {
        RowBox {
          HStack(spacing: 16) {
            Text("Parakeet").font(.titleText)
            Spacer(minLength: 0)
            Label("Ready", systemImage: "checkmark.circle")
              .font(.titleText)
              .foregroundStyle(Color.accent)
          }
          .frame(minHeight: 64)
          .accessibilityElement(children: .combine)
        }
      } else {
        SpeechModelStatus(status: model.speech.status) {
          Task { await model.retryTranscripts() }
        }
        .frame(width: 520)
        Text(
          model.speech.status == .failed
            ? "You can still record. Keep Keetra open: recordings wait until Parakeet has downloaded."
            : "You can record now. Keep Keetra open until your transcript is ready."
        )
        .font(.bodySmall)
        .foregroundStyle(Color.onSurfaceMuted)
      }
    }
  }
}

/// How far the person is with the record hotkey, which decides what its screen says.
enum RecordHotkeyLesson {
  /// Cleared, or something else uses its keys.
  case off
  case untried(KeyCombination)
  case recording(KeyCombination)
  case saved

  /// `keys` are the ones that work. `hasRecorded` is about this screen only.
  init(
    keys: KeyCombination?, phase: CaptureModel.Phase, hasRecorded: Bool, hasUnsavedText: Bool
  ) {
    self =
      switch (keys, phase) {
      case (nil, _): .off
      // Or the first title would come back for the moment that the save takes.
      case (let keys?, .recording), (let keys?, .saving): .recording(keys)
      case (let keys?, _): hasRecorded && !hasUnsavedText ? .saved : .untried(keys)
      }
  }

  var title: AttributedString {
    switch self {
    case .off: "Your record hotkey is off or taken"
    case .untried(let keys): "Press " + Self.styled(keys) + " to start recording"
    case .recording(let keys): "Recording. Press " + Self.styled(keys) + " to stop"
    case .saved: "That's it. Your recording is saved."
    }
  }

  fileprivate var text: String {
    switch self {
    case .off: "Choose another to start recording from any app."
    case .untried, .recording: "You can change this later in Settings."
    case .saved: "You can change the hotkey later in Settings."
    }
  }

  private static func styled(_ keys: KeyCombination) -> AttributedString {
    var label = AttributedString(keys.modifierSymbols)
    // Or the symbols touch in this font, as in `KeyCombination.text`.
    label.tracking = 3
    label += AttributedString(keys.key)
    label.font = .keysLarge
    label.foregroundColor = .accent
    return label
  }
}

private struct RecordHotkeyStep: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys
  @Environment(\.openSettings) private var openSettings
  @AppStorage(SettingsView.paneKey) private var settingsPane = SettingsView.Pane.general
  @State private var hasRecorded = false
  @State private var names = DrawnKeyboard.currentNames

  var body: some View {
    // Named again, or the title and the drawing could disagree after a change of keyboard layout.
    let keys = hotkeys.workingKeys(of: .record)?.namedByCurrentLayout
    let lesson = RecordHotkeyLesson(
      keys: keys, phase: model.phase, hasRecorded: hasRecorded,
      hasUnsavedText: model.hasUnsavedText)
    let isUntried = if case .untried = lesson { true } else { false }
    VStack(spacing: 24) {
      DrawnKeyboard(
        hotkey: keys, isLooping: isUntried && model.phase != .starting,
        presses: hotkeys.recordPresses, names: names
      )
      .frame(maxWidth: .infinity)
      .frame(height: 254)
      .background(
        LinearGradient(
          colors: [.accentContainer, .surfaceNote], startPoint: .top, endPoint: .bottom)
      )
      .accessibilityHidden(true)
      VStack(spacing: 16) {
        StepTitle(title: lesson.title, text: lesson.text)
        if case .off = lesson {
          Button("Open Hotkey Settings") {
            settingsPane = .hotkeys
            openSettings()
          }
          .buttonStyle(ControlButtonStyle(kind: .secondary))
        }
      }
    }
    .onChange(of: model.isRecording, initial: true) {
      if model.isRecording { hasRecorded = true }
    }
    .onReceive(
      DistributedNotificationCenter.default().publisher(
        for: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String))
    ) { _ in
      names = DrawnKeyboard.currentNames
    }
  }
}

private struct TryItStep: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys
  @State private var recorded: Capture.ID?

  var body: some View {
    // The screenshot in a new capture isn't part of the task.
    let working = hotkeys.working.filter { $0 != .screenshotInNewCapture }
    VStack(spacing: 16) {
      StepTitle(
        title: "Record, stop, then copy as Markdown",
        text: "Try it from any app. Screenshots and stars are optional.")
      RowBox {
        if working.isEmpty {
          Text("Keetra's hotkeys are off or taken. Choose others in Keetra › Settings › Hotkeys.")
            .font(.bodySmall)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        ForEach(working, id: \.self) { hotkey in
          if hotkey != working.first { Rectangle().fill(Color.outline).frame(height: 1) }
          row(hotkey, isUsed: hotkeys.used.contains(hotkey))
        }
        Rectangle().fill(Color.outline).frame(height: 1)
        HStack(spacing: 16) {
          screenWithHUD
          Text(
            working.contains(.record)
              ? "Or point at the thin line at the edge of your screen."
              : "To record, point at the thin line at the edge of your screen."
          )
          .font(.bodyText)
          Spacer(minLength: 0)
        }
        .frame(minHeight: 40)
      }
      words
      Text("What you paste into an agent goes to that agent's provider.")
        .font(.bodySmall)
        .foregroundStyle(Color.onSurfaceMuted)
    }
    .onChange(of: model.recordingCapture?.id, initial: true) { _, id in
      // Kept after Stop, so the final transcript shows too.
      if let id { recorded = id }
    }
  }

  private var words: some View {
    let text = recorded.flatMap { model.capture($0)?.latestTranscript }
    return Text(
      text?.ending(maxLength: 130)
        ?? (model.isRecording ? "Listening…" : "Your words show here as you speak.")
    )
    .font(.bodyText)
    .foregroundStyle(text == nil ? Color.onSurfaceMuted : Color.onSurface)
    .lineLimit(2)
    .padding(.horizontal, 16)
    .frame(width: 520, height: 60, alignment: .leading)
    .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(Color.outline) }
  }

  private var screenWithHUD: some View {
    RoundedRectangle(cornerRadius: 3)
      .strokeBorder(Color.onSurfaceMuted)
      .frame(width: 24, height: 16)
      .overlay(alignment: .bottom) {
        Capsule().fill(Color.accent).frame(width: 10, height: 2).padding(.bottom, 3)
      }
      .accessibilityHidden(true)
  }

  private func row(_ hotkey: Hotkey, isUsed: Bool) -> some View {
    HStack(spacing: 16) {
      Image(systemName: isUsed ? "checkmark.circle.fill" : "circle")
        .font(.system(size: 18))
        .foregroundStyle(isUsed ? Color.accent : Color.onSurfaceMuted)
        .frame(width: 24)
      Text(hotkey.name).font(.bodyText)
      Spacer(minLength: 0)
      hotkeys.keys[hotkey]?.text
    }
    .frame(minHeight: 40)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(hotkeys.tooltip(hotkey.name, for: hotkey))
    .accessibilityValue(isUsed ? "Done" : "Not done")
  }
}

private struct StepTitle: View {
  let title: AttributedString
  let text: String

  var body: some View {
    VStack(spacing: 8) {
      Text(title).font(.headlineLarge).accessibilityAddTraits(.isHeader)
      Text(text).font(.bodyText).foregroundStyle(Color.onSurfaceMuted)
    }
    .multilineTextAlignment(.center)
  }
}

private struct RowBox<Rows: View>: View {
  @ViewBuilder let rows: Rows

  var body: some View {
    VStack(spacing: 0) { rows }
      .padding(.horizontal, 16)
      .frame(width: 520)
      .background(Color.surface, in: .rect(cornerRadius: Radius.large))
      .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(Color.outline) }
  }
}
