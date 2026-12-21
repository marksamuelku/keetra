import SwiftUI

enum WelcomeStep: Int, CaseIterable {
  case welcome = 1
  case permissions
  case tryIt

  fileprivate var primaryTitle: String {
    switch self {
    case .welcome: "Get Started"
    case .permissions: "Continue"
    case .tryIt: "Done"
    }
  }
}

/// The Welcome to Keetra window. It opens over the main window, which asks before a quit loses a
/// recording and so has to stay open.
struct WelcomeView: View {
  static let completedKey = "welcomeCompleted"

  /// An unreadable captures folder may hold captures, so its owner isn't taken for a new person.
  nonisolated static func shows(isCompleted: Bool, hasCaptures: Bool, isListUnreadable: Bool)
    -> Bool
  {
    !isCompleted && !hasCaptures && !isListUnreadable
  }

  let model: CaptureModel
  /// Counts Help › Welcome to Keetra, which starts the window over even while it is open.
  let starts: Int
  @Environment(GlobalHotkeys.self) private var hotkeys
  @Environment(\.dismissWindow) private var dismissWindow
  @AppStorage(Self.completedKey) private var isCompleted = false
  @State private var step = WelcomeStep.welcome
  @State private var isQuitting = false

  var body: some View {
    VStack(spacing: 0) {
      header
      Group {
        switch step {
        case .welcome: IntroStep(model: model)
        case .permissions: PermissionsStep()
        case .tryIt: TryItStep(model: model)
        }
      }
      .padding(.horizontal, 48)
      .padding(.top, 24)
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
    // macOS offers to quit and reopen Keetra after a Screen Recording grant, and the person isn't
    // done then. Every other way out is.
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
    ) { _ in
      isQuitting = true
    }
    .onDisappear {
      // Or the closed window's Permissions screen would go on reading the permissions every second.
      step = .welcome
      if !isQuitting { isCompleted = true }
    }
  }

  private func restart() {
    step = .welcome
    hotkeys.used = []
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
      Button("Skip", action: close)
        .buttonStyle(.borderless)
        .foregroundStyle(Color.onSurfaceMuted)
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
        Button("Back") { step = previous }.buttonStyle(ControlButtonStyle(kind: .secondary))
      }
      Button(step.primaryTitle) {
        if let next = WelcomeStep(rawValue: step.rawValue + 1) { step = next } else { close() }
      }
      .buttonStyle(ControlButtonStyle(kind: .primary))
      .keyboardShortcut(.defaultAction)
    }
    .padding(.horizontal, 24)
    .frame(height: 64)
  }
}

private struct IntroStep: View {
  let model: CaptureModel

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
      ModelDownload(model: model)
    }
    .padding(.top, 24)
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
      VStack(alignment: .leading, spacing: 8) {
        Text("Your audio stays on this Mac and is never saved.")
        Text("Keetra goes online only to download its speech model and to check for updates.")
        Text("What you paste into an agent goes to that agent's provider.")
      }
      .font(.bodySmall)
      .foregroundStyle(Color.onSurfaceMuted)
      .frame(width: 520, alignment: .leading)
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

private struct TryItStep: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys

  var body: some View {
    let working = hotkeys.working
    VStack(spacing: 24) {
      StepTitle(
        title: "Try it from any app",
        text: "Start a recording first. Screenshots and stars go into it.")
      RowBox {
        if working.isEmpty {
          Text("Keetra's hotkeys are off or taken. Choose others in Keetra › Settings › Hotkeys.")
            .font(.bodySmall)
            .frame(maxWidth: .infinity, minHeight: 48)
        }
        ForEach(working, id: \.self) { hotkey in
          if hotkey != working.first { Rectangle().fill(Color.outline).frame(height: 1) }
          row(hotkey, isUsed: hotkeys.used.contains(hotkey))
        }
      }
      ModelDownload(model: model)
    }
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
    .frame(minHeight: 48)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(hotkeys.tooltip(hotkey.name, for: hotkey))
    .accessibilityValue(isUsed ? "Done" : "Not done")
  }
}

private struct ModelDownload: View {
  let model: CaptureModel

  var body: some View {
    VStack(spacing: 8) {
      // Unloaded only means that it isn't in memory, which a new person can't act on.
      if model.speech.status != .unloaded {
        SpeechModelStatus(status: model.speech.status) {
          Task { await model.retryTranscripts() }
        }
      }
      switch model.speech.status {
      case .downloading, .preparing:
        Text("Parakeet turns your voice into text. You can go on while it gets ready.")
          .font(.bodySmall)
          .foregroundStyle(Color.onSurfaceMuted)
      case .unloaded, .ready, .failed: EmptyView()
      }
    }
    .frame(width: 520)
  }
}

private struct StepTitle: View {
  let title: String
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
