import SwiftUI

@main
struct KeetraApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate

  init() {
    Font.registerFraunces()
  }

  var body: some Scene {
    Window("Keetra", id: "main") {
      MainView(model: delegate.model)
        .task {
          // The tests run inside the app, and loading would download the speech model on every run.
          if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            await delegate.model.load()
          }
        }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1200, height: 800)
  }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
  let model = CaptureModel(
    store: CaptureStore(root: .applicationSupportDirectory.appending(path: "Keetra/Captures")),
    speech: SpeechModel(
      recognizer: Parakeet(
        modelsFolder: .applicationSupportDirectory.appending(path: "Keetra/Models")),
      idleTime: .seconds(300)))
  private var quitsOnUnhide = false

  /// SwiftUI skips the window's quit dialog while the app is hidden, so the quit starts again once
  /// the window is back.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    // Cancelling a quit that comes from a log out, restart or shutdown cancels that too. The next
    // launch recovers the audio.
    let systemReason = NSAppleEventManager.shared().currentAppleEvent?
      .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))
    guard model.isRecording, sender.isHidden, systemReason == nil else { return .terminateNow }
    quitsOnUnhide = true
    sender.unhide(nil)
    return .terminateCancel
  }

  func applicationDidUnhide(_ notification: Notification) {
    guard quitsOnUnhide else { return }
    quitsOnUnhide = false
    NSApp.terminate(nil)
  }
}
