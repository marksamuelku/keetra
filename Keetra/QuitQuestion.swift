import SwiftUI

/// What Keetra asks before a quit loses audio or text.
extension CaptureModel {
  var quitQuestion: String {
    isRecording ? "Stop recording and quit Keetra?" : "Quit before the transcript is done?"
  }
  var quitButton: String { isRecording ? "Stop and Quit" : "Quit" }

  var quitMessage: String {
    let message =
      switch quitRisk {
      case .wholeRecording:
        "No text is saved yet, and Keetra doesn't save audio. This recording will be lost."
      case .endOfRecording:
        """
        The text saved so far is kept. Keetra doesn't save audio, so the rest of this recording \
        will be lost.
        """
      case .finalTranscript:
        """
        Keetra doesn't save audio, so anything not transcribed yet will be lost. Text already in \
        the capture is kept.
        """
      case .unsavedText:
        """
        Keetra couldn't save some of the text, so it can be lost. Before you quit, check that your \
        disk has free space and that no capture is marked as damaged. Keetra doesn't save audio, so \
        anything not transcribed yet will be lost.
        """
      case nil: ""
      }
    guard quitLosesEarlierRecordings else { return message }
    return message
      + " Earlier recordings still wait for their transcript. Their audio will be lost too"
      + (hasUnsavedText ? ", and text that Keetra couldn't save can be lost." : ".")
  }

  /// Asks in a panel of its own. Bringing the window's Space forward instead doesn't work for a quit
  /// from outside Keetra, such as from the Dock: macOS can refuse it.
  ///
  /// Once nothing is lost any more, the question closes unanswered. Like the main window's dialog, that
  /// lets a log out go on, and cancels a quit the person asked for.
  func confirmsQuitOnThisSpace() -> Bool {
    // Before the panel opens, because the quit's event is only current until another one arrives.
    let isForSystem = NSApp.isQuittingForSystem
    let panel = QuitPanel(model: self)
    defer { panel.orderOut(nil) }
    panel.orderFrontRegardless()
    let answer = NSApp.runModal(for: panel)
    return answer == .OK || (answer == .stop && isForSystem)
  }
}

/// Shows on every Space. macOS keeps an `NSAlert` hidden while another app is full screen, whatever its
/// level and collection behaviour: only a panel that is non-activating from the start shows there.
private final class QuitPanel: NSPanel {
  init(model: CaptureModel) {
    super.init(
      contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
      backing: .buffered, defer: false)
    // Hidden, but VoiceOver reads it.
    title = model.quitQuestion
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    isFloatingPanel = true
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let content = NSHostingView(rootView: QuitQuestion(model: model))
    // Or the hidden title bar adds its height.
    content.safeAreaRegions = []
    contentView = content
    setContentSize(content.fittingSize)
    center()
  }

  override var canBecomeKey: Bool { true }
}

struct QuitQuestion: View {
  let model: CaptureModel

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(model.quitQuestion).font(.titleText)
      Text(model.quitMessage)
        .font(.bodySmall)
        .foregroundStyle(Color.onSurfaceMuted)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        Spacer()
        Button(model.quitButton) { NSApp.stopModal(withCode: .OK) }
          .buttonStyle(ControlButtonStyle(kind: .secondary))
        Button("Cancel") { NSApp.stopModal(withCode: .cancel) }
          .buttonStyle(ControlButtonStyle(kind: .primary))
          .keyboardShortcut(.defaultAction)
          // A button takes one shortcut.
          .background {
            Button("Cancel") { NSApp.stopModal(withCode: .cancel) }
              .keyboardShortcut(.cancelAction)
              .hidden()
          }
      }
      .padding(.top, 8)
    }
    .padding(24)
    .frame(width: 400)
    .foregroundStyle(Color.onSurface)
    .background(Color.surfaceCard)
    .onChange(of: model.quitRisk == nil) { _, isSafe in
      guard isSafe else { return }
      NSApp.stopModal()
      // Outside an event's handling, the modal loop only sees the stop at the next event.
      if let wakeUp = NSEvent.otherEvent(
        with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)
      {
        NSApp.postEvent(wakeUp, atStart: false)
      }
    }
  }
}
