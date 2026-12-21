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

  var settingsURL: URL {
    let pane =
      switch self {
      case .microphone: "Privacy_Microphone"
      case .screenRecording: "Privacy_ScreenCapture"
      }
    return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
  }

  /// The Microphone list takes no dropped apps, so only Screen Recording gets the helper.
  @MainActor func openSettings() {
    NSWorkspace.shared.open(settingsURL)
    if self == .screenRecording { PermissionHelper.show() }
  }
}
