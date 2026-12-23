import ServiceManagement
import Sparkle
import SwiftUI

struct SettingsView: View {
  enum Pane: String {
    case general, hotkeys
  }

  /// In the user defaults, so that a notice can open Settings on the tab it is about.
  static let paneKey = "settings.pane"

  let updater: SPUUpdater
  @AppStorage(Self.paneKey) private var pane = Pane.general

  var body: some View {
    TabView(selection: $pane) {
      Tab("General", systemImage: "gearshape", value: Pane.general) {
        GeneralSettings(updater: updater)
      }
      Tab("Hotkeys", systemImage: "keyboard", value: Pane.hotkeys) { HotkeySettings() }
    }
  }
}

extension View {
  func settingsForm() -> some View {
    formStyle(.grouped)
      .scrollContentBackground(.hidden)
      // The form ignores `listRowBackground` and draws its own row colour over this.
      .background(Color.surfaceCard)
      .foregroundStyle(Color.onSurface)
      .tint(Color.accent)
      .frame(width: 560)
      .fixedSize(horizontal: false, vertical: true)
  }
}

private struct GeneralSettings: View {
  let updater: SPUUpdater
  // Read from the system each time, never stored: the person can also change it in Login Items.
  @State private var launchAtLogin = LaunchAtLogin.off
  @State private var failure: String?

  var body: some View {
    Form {
      // A closure, not the method: CI's Swift 6.3.3 crashes in IRGen on the method reference.
      Toggle(isOn: Binding(get: { launchAtLogin != .off }, set: { setLaunchesAtLogin($0) })) {
        Text("Launch Keetra at Login").font(.bodyText)
        Text("Its hotkeys work as soon as you log in.")
          .font(.bodySmall)
          .foregroundStyle(Color.onSurfaceMuted)
      }
      .toggleStyle(.switch)
      if let problem {
        HStack(spacing: 16) {
          Label(problem, systemImage: "exclamationmark.triangle")
            .font(.bodySmall)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          if launchAtLogin == .awaitingApproval {
            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
              .buttonStyle(ControlButtonStyle(kind: .primary))
              .fixedSize()
          }
        }
      }
      UpdateSetting(updater: updater)
    }
    .settingsForm()
    .onAppear { readLaunchAtLogin(turningOn: false) }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      readLaunchAtLogin(turningOn: false)
    }
    .onChange(of: problem) {
      if let problem { AccessibilityNotification.Announcement(problem).post() }
    }
  }

  private var problem: String? {
    failure
      ?? (launchAtLogin == .awaitingApproval
        ? "Turn Keetra on in System Settings › General › Login Items to launch it at login." : nil)
  }

  private func readLaunchAtLogin(turningOn: Bool) {
    launchAtLogin = LaunchAtLogin(
      SMAppService.mainApp.status, after: launchAtLogin, turningOn: turningOn)
    failure = nil
  }

  private func setLaunchesAtLogin(_ isOn: Bool) {
    do {
      if isOn {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
      readLaunchAtLogin(turningOn: isOn)
    } catch {
      readLaunchAtLogin(turningOn: isOn)
      // Not approved in Login Items: register() throws, and the row already says what to do.
      if !isOn || launchAtLogin != .awaitingApproval {
        failure =
          "Couldn't turn \(isOn ? "on" : "off") launch at login: \(error.localizedDescription)"
      }
    }
  }
}

enum LaunchAtLogin: Equatable {
  case off, on
  /// Turned on here, but not yet allowed in System Settings › General › Login Items.
  case awaitingApproval

  /// The system reports `requiresApproval` both while a turn-on waits for the person and after the
  /// person turned Keetra off in Login Items. Only a turn-on here makes it the first, and it stays so
  /// until the system reports another status.
  init(_ status: SMAppService.Status, after previous: LaunchAtLogin, turningOn: Bool) {
    self =
      switch status {
      case .enabled: .on
      case .requiresApproval where turningOn || previous == .awaitingApproval: .awaitingApproval
      default: .off
      }
  }
}
