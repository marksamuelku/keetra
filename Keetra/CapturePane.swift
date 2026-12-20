import SwiftUI

struct CapturePane: View {
  let model: CaptureModel
  @State private var draft = ""

  var body: some View {
    VStack(spacing: 0) {
      if let problem = model.problem {
        ProblemNotice(problem: problem, dismiss: model.dismissProblem).padding(24)
      }
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
      if model.additionTarget != nil {
        // Gets its height first, so a long notice or timeline can't push it out of a short window.
        Composer(model: model, draft: $draft).padding(24).layoutPriority(1)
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
      case .starting:
        ProgressView("Starting the microphone…")
      case .saving:
        ProgressView("Saving your capture…")
      case .loading:
        ProgressView()
      case .idle:
        if !model.captures.isEmpty {
          EmptyPane(title: "No capture selected", message: "Choose one from the list.")
        } else if model.isListUnreadable {
          EmptyPane(title: "Your captures can't be shown", message: "Reopen Keetra to try again.")
        } else {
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
