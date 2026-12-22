import SwiftUI

/// Whether a view of the main window shows a file panel. A quit dialog can't open over one, and AppKit
/// would ignore every later quit while the first one waits for it.
struct FilePanelIsOpen: PreferenceKey {
  static let defaultValue = false
  static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct MainView: View {
  let model: CaptureModel
  @State private var isDropTargeted = false
  @State private var screenshot: ScreenshotViewer.Opening?
  /// By name, because the timeline and its thumbnails are built again when a recording stops.
  @FocusState private var focusedScreenshot: ScreenshotViewer.Opening?
  @State private var quitAnswer: Timer?
  @State private var isFilePanelOpen = false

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
    .onPreferenceChange(FilePanelIsOpen.self) { [$isFilePanelOpen] in
      $isFilePanelOpen.wrappedValue = $0
    }
    // The app delegate asks when this doesn't.
    .dismissalConfirmationDialog(
      model.quitQuestion,
      shouldPresent: model.quitRisk != nil && !isFilePanelOpen
    ) {
      // Here too, because after this dialog SwiftUI quits without asking the app delegate.
      Button(model.quitButton) {
        if !model.finishTranscriptEditBeforeQuit() {
          model.isQuitCancelled = true
          NSApp.reply(toApplicationShouldTerminate: false)
        }
      }
    } message: {
      Text(model.quitMessage)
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
              || (!isAsking && model.submitCorrectionsBeforeQuit()))
        }
      }
      RunLoop.main.add(answer, forMode: .modalPanel)
      quitAnswer = answer
    }
  }
}
