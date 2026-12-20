import SwiftUI

struct MainView: View {
  let model: CaptureModel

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
    .dismissalConfirmationDialog(
      "Stop recording and quit Keetra?", shouldPresent: model.isRecording
    ) {
      Button("Stop and Quit") {}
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
