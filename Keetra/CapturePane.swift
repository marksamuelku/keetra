import SwiftUI

struct CapturePane: View {
  let model: CaptureModel
  @State private var draft = ""

  var body: some View {
    VStack(spacing: 0) {
      if let problem = model.problem {
        ProblemNotice(problem: problem).padding(24)
      }
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
      if model.additionTarget != nil {
        Composer(model: model, draft: $draft).padding(24)
      }
    }
  }

  @ViewBuilder private var content: some View {
    if let capture = model.selectedCapture {
      CaptureDetail(model: model, capture: capture).id(capture.id)
    } else if let capture = model.recordingCapture, !capture.entries.isEmpty {
      CaptureDetail(model: model, capture: capture).id(capture.id)
    } else {
      switch model.phase {
      case .recording:
        EmptyPane(title: "Recording", message: "Click Stop when you're done.")
      case .saving:
        ProgressView("Saving your capture…")
      case .loading:
        ProgressView()
      case .idle, .starting:
        if !model.captures.isEmpty {
          EmptyPane(title: "No capture selected", message: "Choose one from the list.")
        } else if model.problem != .cannotReadCaptures {
          EmptyPane(
            title: "No captures yet",
            message: "Click Record and start talking. Your capture appears in the list.")
        }
      }
    }
  }
}

private struct EmptyPane: View {
  let title: String
  let message: String

  var body: some View {
    VStack(spacing: 8) {
      Text(title).font(.headlineLarge).accessibilityAddTraits(.isHeader)
      Text(message).font(.bodyText).foregroundStyle(Color.onSurfaceMuted)
    }
    .multilineTextAlignment(.center)
    .padding(24)
  }
}
