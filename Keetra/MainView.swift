import SwiftUI

struct MainView: View {
  let model: CaptureModel
  @State private var isDropTargeted = false
  @State private var screenshot: ScreenshotViewer.Opening?
  /// By name, because the timeline and its thumbnails are built again when a recording stops.
  @FocusState private var focusedScreenshot: ScreenshotViewer.Opening?
  @State private var quitAnswer: Timer?

  var body: some View {
    GeometryReader { window in
      HStack(spacing: 0) {
        CaptureList(model: model)
          // Gives way before the pane reaches its minimum of 400 pt.
          .frame(width: min(312, window.size.width - 401))
          .background(Color.surfaceSidebar, ignoresSafeAreaEdges: .all)
        Rectangle()
          .fill(Color.outline)
          .frame(width: 1)
          .ignoresSafeArea()
        CapturePane(model: model)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color.surfaceCard, ignoresSafeAreaEdges: .all)
      }
    }
    .frame(minWidth: 681, minHeight: 400)
    .foregroundStyle(Color.onSurface)
    .tint(Color.accent)
    .environment(\.openScreenshot, $screenshot)
    .environment(\.focusedScreenshot, $focusedScreenshot)
    .overlay {
      if let screenshot {
        ScreenshotViewer(model: model, opening: screenshot) {
          self.screenshot = nil
          // In the next update, once the viewer has let go of the focus.
          DispatchQueue.main.async { focusedScreenshot = screenshot }
        }
      }
    }
    .overlay {
      if isDropTargeted {
        Text("Drop to add to \(model.recordingCapture == nil ? "this capture" : "the recording")")
          .font(.titleText)
          .padding(16)
          .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.large))
          .overlay {
            RoundedRectangle(cornerRadius: Radius.large).strokeBorder(Color.accent, lineWidth: 2)
          }
      }
    }
    .overlay {
      FileDropTarget(isEnabled: model.additionTarget != nil, isTargeted: $isDropTargeted) { files in
        Task { await model.addFiles(files) }
      }
      .ignoresSafeArea()
    }
    .dismissalConfirmationDialog(
      model.isRecording ? "Stop recording and quit Keetra?" : "Quit before the transcript is done?",
      shouldPresent: model.quitRisk != nil
    ) {
      // Here too, because after this dialog SwiftUI quits without asking the app delegate.
      Button(model.isRecording ? "Stop and Quit" : "Quit") {
        if !model.finishTranscriptEditBeforeQuit() {
          model.isQuitCancelled = true
          NSApp.reply(toApplicationShouldTerminate: false)
        }
      }
    } message: {
      Text(quitMessage)
    }
    .onChange(of: model.quitRisk == nil) { _, isSafe in
      // Or an answer that no quit needed would answer one after a later recording.
      quitAnswer?.invalidate()
      guard isSafe else { return }
      // When the last transcript finishes under the quit dialog, SwiftUI closes the dialog but leaves
      // the quit unanswered, and AppKit then ignores every later quit. A quit can also arrive while
      // SwiftUI still applies this change: it waits for a dialog that never opens, so it goes ahead.
      let isAsking = NSApp.windows.contains { $0.attachedSheet != nil }
      // AppKit drops an answer that comes before the quit waits, and runs this mode only while one
      // waits or an alert is open. So this stays ready until then.
      // A block wouldn't run: Accessibility presses the menu item in a run loop block, and the blocks
      // behind it wait for that one to end.
      let answer = Timer(timeInterval: 0, repeats: false) { _ in
        MainActor.assumeIsolated {
          // A new recording's quit dialog, or the question about a correction, answers the quit.
          guard model.quitRisk == nil, NSApp.modalWindow == nil else { return }
          let isForSystem = NSApp.isQuittingForSystem
          // SwiftUI doesn't ask the app delegate about these quits, which would save the correction.
          if isForSystem { model.finishTranscriptEdit() }
          NSApp.reply(
            toApplicationShouldTerminate: isForSystem
              || (!isAsking && model.submitTranscriptEdit()))
        }
      }
      RunLoop.main.add(answer, forMode: .modalPanel)
      quitAnswer = answer
    }
  }

  private var quitMessage: String {
    let message =
      switch model.quitRisk {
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
    guard model.quitLosesEarlierRecordings else { return message }
    return message
      + " Earlier recordings still wait for their transcript. Their audio will be lost too"
      + (model.hasUnsavedText ? ", and text that Keetra couldn't save can be lost." : ".")
  }
}
