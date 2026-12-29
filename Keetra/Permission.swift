import AVFoundation
import AppKit

/// A macOS permission Keetra needs, and where the person grants it.
enum Permission {
  case microphone
  case screenRecording

  var name: String {
    switch self {
    case .microphone: "Microphone"
    case .screenRecording: "Screen Recording"
    }
  }

  /// `CGRequestScreenCaptureAccess` must never run in Keetra: it keeps its first answer until the
  /// process ends, and the preflight then returns that answer too, so a new grant would go unseen.
  var isGranted: Bool {
    switch self {
    case .microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    case .screenRecording: CGPreflightScreenCaptureAccess()
    }
  }

  /// Whether macOS shows its own dialog when asked, which it does once. Keetra never asks for Screen
  /// Recording (`docs/decisions/0011-screen-recording-without-asking.md`).
  var canAsk: Bool {
    switch self {
    case .microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
    case .screenRecording: false
    }
  }

  var settingsURL: URL {
    let pane =
      switch self {
      case .microphone: "Privacy_Microphone"
      case .screenRecording: "Privacy_ScreenCapture"
      }
    return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
  }

  /// Apps can't be added to the Microphone list by hand, so only Screen Recording gets the helper.
  @MainActor func openSettings() {
    NSWorkspace.shared.open(settingsURL)
    if self == .screenRecording { PermissionHelper.show() } else { PermissionHelper.dismiss() }
  }
}
