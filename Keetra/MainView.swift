import SwiftUI

struct MainView: View {
  let model: CaptureModel
  @State private var isDropTargeted = false
  @State private var screenshot: ScreenshotViewer.Opening?

  var body: some View {
    HStack(spacing: 0) {
      CaptureList(model: model)
        .frame(width: 280)
        .background(Color.surfaceSidebar, ignoresSafeAreaEdges: .all)
      Rectangle()
        .fill(Color.outline)
        .frame(width: 1)
        .ignoresSafeArea()
      CapturePane(model: model)
        .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.surfaceCard, ignoresSafeAreaEdges: .all)
    }
    .frame(minHeight: 400)
    .foregroundStyle(Color.onSurface)
    .tint(Color.accent)
    .overlay {
      if isDropTargeted {
        Text("Drop to add to \(model.recordingCapture == nil ? "this capture" : "the recording")")
          .font(.titleText)
          .padding(16)
          .background(Color.surfaceCard, in: .rect(cornerRadius: 12))
          .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accent, lineWidth: 2) }
      }
    }
    .overlay {
      FileDropTarget(isEnabled: model.additionTarget != nil, isTargeted: $isDropTargeted) { files in
        Task { await model.addFiles(files) }
      }
      .ignoresSafeArea()
    }
    .environment(\.openScreenshot, $screenshot)
    .overlay {
      if let screenshot {
        ScreenshotViewer(model: model, opening: screenshot) {
          self.screenshot = nil
          // In the next update, once the viewer has let go of the focus.
          DispatchQueue.main.async(execute: screenshot.returnFocus)
        }
      }
    }
    .dismissalConfirmationDialog(
      "Stop recording and quit Keetra?", shouldPresent: model.isRecording
    ) {
      // Here too, because after this dialog SwiftUI quits without asking the app delegate.
      Button("Stop and Quit") { model.finishTranscriptEdit() }
    } message: {
      Text(
        "Your audio so far is kept. The next time you open Keetra, it finishes saving the capture.")
    }
    .onChange(of: model.isRecording) { _, isRecording in
      // When recording ends under the quit dialog, SwiftUI closes the dialog but leaves the quit
      // unanswered, and AppKit then ignores every later quit.
      if !isRecording { NSApp.reply(toApplicationShouldTerminate: false) }
    }
  }
}
