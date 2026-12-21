import SwiftUI

struct MainView: View {
  let model: CaptureModel
  @State private var isDropTargeted = false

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
    .dismissalConfirmationDialog(
      model.isRecording ? "Stop recording and quit Keetra?" : "Quit before the transcript is done?",
      shouldPresent: model.quitRisk != nil
    ) {
      Button(model.isRecording ? "Stop and Quit" : "Quit") {}
    } message: {
      switch model.quitRisk {
      case .wholeRecording:
        Text(
          "Nothing is transcribed yet, and Keetra doesn't save audio. This recording will be lost.")
      case .endOfRecording:
        Text(
          """
          The text so far is kept. Keetra doesn't save audio, so anything not transcribed yet will \
          be lost.
          """)
      case .finalTranscript:
        Text(
          """
          Keetra doesn't save audio, so anything not transcribed yet will be lost. Text already in \
          the capture is kept.
          """)
      case nil: EmptyView()
      }
    }
    .onChange(of: model.quitRisk == nil) { _, isSafe in
      // When the last transcript finishes under the quit dialog, SwiftUI closes the dialog but leaves
      // the quit unanswered, and AppKit then ignores every later quit.
      if isSafe { NSApp.reply(toApplicationShouldTerminate: false) }
    }
  }
}
