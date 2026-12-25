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
  var isWelcomeWindow: Bool { identifier?.rawValue == "welcome" }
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
    return alert.runModal() == .alertSecondButtonReturn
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
    NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: nil, queue: .main
    ) { [weak self] notification in
      let closing = notification.object as? NSWindow
      MainActor.assumeIsolated {
        guard let self, let closing else { return }
        if closing.isMainKeetraWindow {
          self.model.isWindowClosed = true
          self.model.openScreenshot = nil
          // Their fields go with the window, so no click elsewhere can end them.
          self.model.finishRename()
          self.model.finishTranscriptEdit()
          self.model.discardEmptyCaptures()
        }
        // The person isn't done when a quit closes it. macOS offers to quit and reopen Keetra after a
        // Screen Recording grant.
        if closing.isWelcomeWindow, !self.isQuitting {
          UserDefaults.standard.set(true, forKey: WelcomeView.completedKey)
          // On a first launch it was the only window. `windows` can still have a closed one.
          let isMainOpen = NSApp.windows.contains {
            $0.isMainKeetraWindow && ($0.isVisible || $0.isMiniaturized)
          }
          if !isMainOpen { self.openMainWindow?() }
        }
      }
    }
    let hud = HUDPanel(model: model, hotkeys: hotkeys)
    hud.state.openMainWindow = { [weak self] in self?.openMainWindow?() }
    hud.orderFrontRegardless()
    self.hud = hud
    PermissionHelper.showKeetraWindow = { [weak self] in self?.showWindow() }
    hotkeys.start { [model, hotkeys] hotkey in
      hud.moveToActiveDisplay()
      if let obstacle = model.obstacle(to: hotkey, hotkeys: hotkeys) {
        NSSound.beep()
        model.feedback = CaptureModel.Feedback(kind: .refused(obstacle))
        return
      }
      switch hotkey {
      case .record:
        Task { if model.isRecording { await model.stop() } else { await model.record() } }
      case .copyLatest:
        if model.copyLatest(take: NSPasteboard.general.take) {
          hotkeys.used.insert(hotkey)
        } else {
          NSSound.beep()
        }
      case .screenshot:
        Task { if await model.takeScreenshot() { hotkeys.used.insert(hotkey) } }
      case .screenshotInNewCapture:
        Task { if await model.takeScreenshotInNewCapture() { hotkeys.used.insert(hotkey) } }
      case .star:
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

  /// Its hotkeys, the HUD and a recording go on without a window
  /// (`docs/decisions/0021-running-without-a-window.md`).
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  /// For a click on the Dock icon. AppKit's `hasVisibleWindows` also counts the HUD.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    let isOpen = sender.windows.contains {
      ($0.isMainKeetraWindow || $0.isWelcomeWindow) && ($0.isVisible || $0.isMiniaturized)
    }
    if !isOpen { openMainWindow?() }
    return isOpen
  }

  /// Puts a window in view as a click on the Dock icon does, also while another app stays active.
  private func showWindow() {
    // A hidden app's windows don't count as visible, and the main one would open beside Welcome.
    NSApp.unhideWithoutActivation()
    _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
    let windows = NSApp.orderedWindows.filter { $0.isMainKeetraWindow || $0.isWelcomeWindow }
    let window =
      windows.first(where: \.isVisible) ?? windows.first(where: \.isMiniaturized)
      ?? NSApp.windows.first(where: \.isMainKeetraWindow)
    window?.makeKeyAndOrderFront(nil)
    window?.orderFrontRegardless()
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    // Read before a question opens, because the quit's event is only current until another one arrives.
    let isForSystem = sender.isQuittingForSystem
    if model.quitRisk != nil, !model.confirmsQuit(isForSystem: isForSystem) {
      return .terminateCancel
    }
    if isForSystem {
      model.finishTranscriptEdit()
      return .terminateNow
    }
    return model.finishTranscriptEditBeforeQuit() ? .terminateNow : .terminateCancel
  }

  func applicationWillTerminate(_ notification: Notification) {
    isQuitting = true
    model.saveBeforeQuit()
  }
}
