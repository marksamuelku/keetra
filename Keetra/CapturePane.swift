import SwiftUI

struct CapturePane: View {
  let model: CaptureModel

  var body: some View {
    GeometryReader { pane in
      let isNarrow = pane.size.width < 560
      VStack(spacing: 0) {
        if let problem = model.problem {
          ProblemNotice(problem: problem, dismiss: model.dismissProblem)
            .padding(isNarrow ? 16 : 34)
        }
        content(isNarrow: isNarrow).frame(maxWidth: .infinity, maxHeight: .infinity)
        if let target = model.additionTarget {
          // Gets its height first, so a long notice or timeline can't push it out of a short window.
          Composer(
            model: model,
            draft: Binding {
              model.drafts[target.id, default: ""]
            } set: {
              model.drafts[target.id] = $0
            }
          )
          // Its text selection is a place in this capture's draft.
          .id(target.id)
          .padding(.horizontal, isNarrow ? 16 : 34)
          .padding(.top, 8)
          .padding(.bottom, isNarrow ? 16 : 26)
          .layoutPriority(1)
        }
      }
    }
  }

  @ViewBuilder private func content(isNarrow: Bool) -> some View {
    if let capture = model.selectedCapture ?? model.recordingCapture {
      CaptureDetail(model: model, capture: capture, isNarrow: isNarrow).id(capture.id)
    } else {
      switch model.phase {
      case .starting:
        ProgressView("Starting the microphone…")
      // `recordingCapture` is shown while recording.
      case .recording, .saving:
        ProgressView("Saving your capture…")
      case .loading:
        ProgressView()
      case .idle:
        if !model.captures.isEmpty {
          EmptyPane(title: "No capture selected", message: "Choose one from the list.") {}
        } else if model.isListUnreadable {
          EmptyPane(title: "Your captures can't be shown", message: "Reopen Keetra to try again.") {
          }
        } else {
          EmptyPane(
            title: "No captures yet",
            message:
              "Click Record and start talking, or add notes, files and screenshots without recording."
          ) {
            Button("New capture", action: model.startNewCapture)
              .buttonStyle(ControlButtonStyle(kind: .secondary))
              .padding(.top, 8)
          }
        }
      }
    }
  }
}

private struct EmptyPane<Actions: View>: View {
  let title: String
  let message: String
  @ViewBuilder var actions: Actions

  var body: some View {
    VStack(spacing: 8) {
      Text(title).font(.headlineLarge).accessibilityAddTraits(.isHeader)
      Text(message).font(.bodyText).foregroundStyle(Color.onSurfaceMuted)
      actions
    }
    .multilineTextAlignment(.center)
    .padding(24)
  }
}
