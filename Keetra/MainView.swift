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
  }
}
