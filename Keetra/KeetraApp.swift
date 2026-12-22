import Sparkle
import SwiftUI

@main
struct KeetraApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  @Environment(\.openWindow) private var openWindow
  @State private var welcomeStarts = 0

  private static let website = URL(string: "https://marksamuelku.github.io/keetra/")!

  init() {
    Font.registerGeist()
  }

  var body: some Scene {
    Window("Keetra", id: "main") {
      MainView(model: delegate.model)
        .environment(delegate.hotkeys)
        .onAppear { delegate.openMainWindow = { openWindow(id: "main") } }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultLaunchBehavior(AppDelegate.startsWithWelcome ? .suppressed : .presented)
    .defaultSize(width: 1200, height: 800)
    .commands {
      CommandGroup(after: .appInfo) { CheckForUpdatesButton(updater: delegate.updates.updater) }
      CaptureCommands(model: delegate.model)
      // Not after it: the system's own item opens a help book, which Keetra doesn't have.
      CommandGroup(replacing: .help) {
        Link("Keetra Help", destination: KeetraApp.website).keyboardShortcut("?")
        Button("Welcome to Keetra") {
          welcomeStarts += 1
          openWindow(id: "welcome")
        }
      }
    }
    Window("Welcome to Keetra", id: "welcome") {
      WelcomeView(model: delegate.model, starts: welcomeStarts)
        .environment(delegate.hotkeys)
        .onAppear { delegate.openMainWindow = { openWindow(id: "main") } }
    }
    .windowStyle(.hiddenTitleBar)
    .windowResizability(.contentSize)
    .defaultPosition(.center)
    .defaultLaunchBehavior(AppDelegate.startsWithWelcome ? .presented : .suppressed)
    // Restored, one opened from Help would show again at the next launch.
    .restorationBehavior(.disabled)
    Settings { SettingsView(updater: delegate.updates.updater).environment(delegate.hotkeys) }
  }
}

/// The tests run inside the app.
private let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

extension NSWindow {
  /// Whether this is the two-pane window. SwiftUI names a window after its scene.
  var isMainKeetraWindow: Bool { identifier?.rawValue == "main" }
  fileprivate var isWelcomeWindow: Bool { identifier?.rawValue == "welcome" }
}

extension NSApplication {
  /// Whether the quit that waits for an answer comes from a log out, restart or shutdown.
  /// Cancelling it cancels that too.
  var isQuittingForSystem: Bool {
    NSAppleEventManager.shared().currentAppleEvent?
      .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
  }
}

extension CaptureModel {
  /// Asks before a correction that can't be saved is lost, also one that only a notice still has.
  /// Returns false when the person cancels the quit, and keeps the correction.
  func finishTranscriptEditBeforeQuit() -> Bool {
    if submitCorrectionsBeforeQuit() { return true }
    let alert = NSAlert()
    alert.messageText = "Quit without saving your correction?"
    alert.informativeText =
      "Keetra couldn't save the transcript text you changed. If you quit now, the change is lost."
    alert.addCancelButton()
    alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
    guard alert.runModal() == .alertSecondButtonReturn else { return false }
    // Or the closed window comes back for it.
    cancelTranscriptEdit()
    forgetDroppedCorrections()
    return true
  }

  /// Whether Keetra quits now that its window has closed. Saves the open correction either way.
  func quitsAfterWindowClosed() -> Bool {
    defer { isQuitCancelled = false }
    return submitCorrectionsBeforeQuit() && !isQuitCancelled
  }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
  private static let store = CaptureStore(
    root: .applicationSupportDirectory.appending(path: "Keetra/Captures"))

  /// Read before SwiftUI opens the first window, so a new person never sees the main one behind it.
  static let startsWithWelcome =
    !isTesting
    && WelcomeView.opensAtLaunch(
      isCompleted: UserDefaults.standard.bool(forKey: WelcomeView.completedKey), store: store)
  let model = CaptureModel(
    store: store,
    speech: SpeechModel(
      recognizer: Parakeet(
        sharedModels: .applicationSupportDirectory.appending(path: "FluidAudio/Models"),
        ownModels: .applicationSupportDirectory.appending(path: "Keetra/Models")),
      idleTime: .seconds(300),
      isPrepared: UserDefaults.standard.bool(forKey: Parakeet.preparedKey)),
    microphone: SystemMicrophone(),
    // A cold start of the microphone takes about 3 seconds.
    firstAudioLimit: .seconds(10))
  let hotkeys = GlobalHotkeys()
  let updates = SPUStandardUpdaterController(
    startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
  var openMainWindow: (() -> Void)?
  private var quitsOnUnhide = false
  private var hasClosedMainWindow = false
  private var isQuitting = false
  private var hud: HUDPanel?

  func applicationDidFinishLaunching(_ notification: Notification) {
    // A test run would download the speech model, and take the person's hotkeys from the copy of
    // Keetra they use.
    guard !isTesting else { return }
    Task {
      await model.load()
      // Or the Welcome window would show once this person has deleted every capture.
      if !model.captures.isEmpty {
        UserDefaults.standard.set(true, forKey: WelcomeView.completedKey)
      }
    }
    #if !DEBUG
      updates.startUpdater()
    #endif
    // SwiftUI takes the focus from a field only when the click lands on something that wants it.
    NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [model] event in
      MainActor.assumeIsolated {
        // A panel, such as Spelling and Grammar, can act on the open field.
        guard event.window?.canBecomeMain == true else { return }
        let field = event.window?.firstResponder as? NSTextView
        let isInField =
          field.map { $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) } ?? false
        let edit = model.transcriptEdit
        let renaming = model.renaming
        guard !isInField, edit != nil || renaming != nil else { return }
        let notice = model.problem
        Task {
          // Saving can show or remove the notice above the timeline. While the button is down, that
          // moves what was clicked away from the pointer, and the click is lost.
          // The event too: the button is up a little before Keetra handles its release.
          while NSEvent.pressedMouseButtons != 0
            || [.leftMouseDown, .leftMouseDragged, .pressure].contains(NSApp.currentEvent?.type)
          {
            try? await Task.sleep(for: .milliseconds(20))
          }
          // The click can have opened another name.
          if model.renaming == renaming { model.finishRename() }
          if let edit { model.finishTranscriptEdit(edit, afterClickOver: notice) }
        }
      }
      return event
    }
    // Keetra quits with its last window. Closing the main window asks before a recording is lost, and
    // closing Settings doesn't. So Settings, Welcome and the permission helper close with it.
    NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: nil, queue: .main
    ) { [weak self] notification in
      let closing = notification.object as? NSWindow
      MainActor.assumeIsolated {
        guard let self, let closing else { return }
        if closing.isWelcomeWindow {
          // The person isn't done when a quit closes it, or the main window takes it along. macOS offers
          // to quit and reopen Keetra after a Screen Recording grant.
          if !self.isQuitting, !self.hasClosedMainWindow {
            UserDefaults.standard.set(true, forKey: WelcomeView.completedKey)
          }
          // On a first launch it was the only window. Otherwise the main one is there, even when it is
          // closing and takes this one with it.
          if !NSApp.windows.contains(where: \.isMainKeetraWindow) { self.openMainWindow?() }
        }
        guard closing.isMainKeetraWindow else { return }
        self.hasClosedMainWindow = true
        for window in NSApp.windows where window != closing && window.canBecomeMain {
          window.close()
        }
        PermissionHelper.dismiss()
      }
    }
    let hud = HUDPanel(model: model, hotkeys: hotkeys)
    hud.state.openMainWindow = { [weak self] in self?.openMainWindow?() }
    hud.orderFrontRegardless()
    self.hud = hud
    hotkeys.start { [model, hotkeys] hotkey in
      hud.moveToActiveDisplay()
      switch hotkey {
      case .record:
        switch model.phase {
        case .idle: Task { await model.record { hotkeys.used.insert(hotkey) } }
        case .recording:
          hotkeys.used.insert(hotkey)
          Task { await model.stop() }
        case .loading, .starting, .saving: NSSound.beep()
        }
      case .screenshot:
        if model.additionTarget == nil { NSSound.beep() }
        Task { if await model.takeScreenshot() { hotkeys.used.insert(hotkey) } }
      case .star:
        if !model.isRecording { NSSound.beep() }
        if model.star() { hotkeys.used.insert(hotkey) }
      }
    } onClashChange: { [model, hotkeys] in
      model.updateTakenHotkeys(
        byTheMac: hotkeys.usedByTheMac.compactMap { hotkeys.keys[$0] },
        byAnotherApp: hotkeys.usedByAnotherApp.compactMap { hotkeys.keys[$0] })
    }
    if !hotkeys.usedByTheMac.isEmpty || !hotkeys.usedByAnotherApp.isEmpty {
      model.showTakenHotkeys(
        byTheMac: hotkeys.usedByTheMac.compactMap { hotkeys.keys[$0] },
        byAnotherApp: hotkeys.usedByAnotherApp.compactMap { hotkeys.keys[$0] })
    }
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    model.clearPermissionProblem(isGranted: \.isGranted)
    model.checkPendingFiles()
  }

  /// Asking here, before the quit starts, brings the window back with its notice. The quit's own alert
  /// would be the last window by then: AppKit asks to quit again each time that one closes.
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // AppKit also asks each time the HUD hides its message while no other window shows, such as after
    // Hide Keetra.
    guard hasClosedMainWindow else { return false }
    hasClosedMainWindow = false
    if model.quitsAfterWindowClosed() { return true }
    // In the next update, once the window has finished closing.
    DispatchQueue.main.async { [self] in openMainWindow?() }
    return false
  }

  /// SwiftUI skips the window's quit dialog while the app is hidden, so a quit with something to ask
  /// starts again once the window is back. That has to come before the question about a correction:
  /// its alert shows the app again, but SwiftUI still skips the dialog of the quit that opened it.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    let mainWindow = sender.windows.first(where: \.isMainKeetraWindow)
    // The Welcome window of a first launch has no quit dialog. This also asks for a log out.
    if mainWindow == nil, model.quitRisk != nil {
      return model.confirmsQuitOnThisSpace() ? .terminateNow : .terminateCancel
    }
    if sender.isQuittingForSystem {
      // SwiftUI didn't ask, as below. A question would cancel the log out while Keetra is hidden.
      if !sender.isHidden, model.quitRisk != nil, !model.confirmsQuitOnThisSpace() {
        return .terminateCancel
      }
      model.finishTranscriptEdit()
      return .terminateNow
    }
    if sender.isHidden,
      !model.finishTranscriptEdit() || model.hasDroppedCorrection || model.quitRisk != nil
    {
      quitsOnUnhide = true
      sender.unhide(nil)
      return .terminateCancel
    }
    // Nor does SwiftUI ask while the window is on another Space or has a file panel open. When it does
    // ask, it doesn't come here. Before the question about a correction, which lets go of its text when
    // the person quits anyway.
    // A minimised window isn't visible, and a closed one was asked about.
    if model.quitRisk != nil, let mainWindow, mainWindow.isVisible || mainWindow.isMiniaturized,
      !model.confirmsQuitOnThisSpace()
    {
      return .terminateCancel
    }
    return model.finishTranscriptEditBeforeQuit() ? .terminateNow : .terminateCancel
  }

  func applicationWillTerminate(_ notification: Notification) {
    isQuitting = true
    model.saveBeforeQuit()
  }

  func applicationDidUnhide(_ notification: Notification) {
    guard quitsOnUnhide else { return }
    quitsOnUnhide = false
    NSApp.terminate(nil)
  }
}
