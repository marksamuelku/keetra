import SwiftUI

struct MainView: View {
  @Bindable var model: CaptureModel
  @State private var isDropTargeted = false
  /// By name, because the timeline and its thumbnails are built again when a recording stops.
  @FocusState private var focusedScreenshot: ScreenshotViewer.Opening?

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
    .focusedSceneValue(\.takesCommands, model.openScreenshot == nil && !model.isFilePanelOpen)
    .environment(\.openScreenshot, $model.openScreenshot)
    .environment(\.focusedScreenshot, $focusedScreenshot)
    .overlay {
      if let screenshot = model.openScreenshot {
        ScreenshotViewer(model: model, opening: screenshot) {
          model.openScreenshot = nil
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
    .onAppear { model.isWindowClosed = false }
  }
}
