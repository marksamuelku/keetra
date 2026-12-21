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
          // Loading would download the speech model on every test run.
          if !isTesting { await delegate.model.load() }
        }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1200, height: 800)
  }
}

/// The tests run inside the app.
private let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

extension NSApplication {
  /// Whether the quit that waits for an answer comes from a log out, restart or shutdown.
  /// Cancelling it cancels that too.
  var isQuittingForSystem: Bool {
    NSAppleEventManager.shared().currentAppleEvent?
      .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
  }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
  let model = CaptureModel(
    store: CaptureStore(root: .applicationSupportDirectory.appending(path: "Keetra/Captures")),
    speech: SpeechModel(
      recognizer: Parakeet(
        modelsFolder: .applicationSupportDirectory.appending(path: "Keetra/Models")),
      idleTime: .seconds(300)),
    microphone: SystemMicrophone(),
    // A cold start of the microphone takes about 3 seconds.
    firstAudioLimit: .seconds(10))
  private var quitsOnUnhide = false
  private var hud: HUDPanel?

  func applicationDidFinishLaunching(_ notification: Notification) {
    // A test run would take the person's hotkeys from the copy of Keetra they use.
    guard !isTesting else { return }
    let hud = HUDPanel(model: model)
    hud.orderFrontRegardless()
    self.hud = hud
    Hotkey.register { [model] hotkey in
      hud.moveToActiveDisplay()
      switch hotkey {
      case .record:
        switch model.phase {
        case .idle: Task { await model.record() }
        case .recording: Task { await model.stop() }
        case .loading, .starting, .saving: NSSound.beep()
        }
      case .screenshot:
        if model.additionTarget == nil { NSSound.beep() }
        Task { await model.takeScreenshot() }
      case .star:
        if !model.isRecording { NSSound.beep() }
        model.star()
      }
    }
    let usedByTheMac = Hotkey.usedByTheMac()
    if !usedByTheMac.isEmpty { model.showTakenHotkeys(usedByTheMac) }
  }

  /// SwiftUI skips the window's quit dialog while the app is hidden, so the quit starts again once
  /// the window is back.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard model.quitRisk != nil, sender.isHidden, !sender.isQuittingForSystem else {
      return .terminateNow
    }
    quitsOnUnhide = true
    sender.unhide(nil)
    return .terminateCancel
  }

  func applicationWillTerminate(_ notification: Notification) { model.saveLengthBeforeQuit() }

  func applicationDidUnhide(_ notification: Notification) {
    guard quitsOnUnhide else { return }
    quitsOnUnhide = false
    NSApp.terminate(nil)
  }
}
