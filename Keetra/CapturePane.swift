import SwiftUI

struct CapturePane: View {
  let model: CaptureModel

  var body: some View {
    VStack(spacing: 0) {
      if let problem = model.problem {
        ProblemNotice(problem: problem).padding(24)
      }
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
      if case .recording(let start) = model.phase {
        RecordingBar(start: start, levels: model.levels) {
          Task { await model.stop() }
        }
        .padding(24)
      }
    }
  }

  @ViewBuilder private var content: some View {
    if let capture = model.selectedCapture {
      CaptureDetail(capture: capture)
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

private struct CaptureDetail: View {
  let capture: Capture

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Untitled capture").font(.headlineLarge).accessibilityAddTraits(.isHeader)
          Text(capture.startedAt, format: .dateTime.weekday(.wide).month().day().hour().minute())
            .font(.bodySmall)
            .foregroundStyle(Color.onSurfaceMuted)
        }
        if capture.audio == .missing {
          Text("This capture has no audio.")
            .font(.bodyText)
            .foregroundStyle(Color.onSurfaceMuted)
        } else {
          AudioEntry(capture: capture)
        }
      }
      .padding(24)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private struct AudioEntry: View {
  let capture: Capture

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 0) {
      Text("0:00")
        .font(.mono)
        .foregroundStyle(Color.onSurfaceMuted)
        .frame(width: 64, alignment: .leading)
      VStack(alignment: .leading, spacing: 8) {
        Label {
          HStack(spacing: 8) {
            Text(
              (capture.audio == .unfinished ? capture.workingAudio : capture.savedAudio)
                .lastPathComponent)
            Text(capture.audio.summary).foregroundStyle(Color.onSurfaceMuted)
          }
          .font(.mono)
        } icon: {
          Image(systemName: "waveform")
        }
        .padding(8)
        .background(Color.surface, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.outline) }
        Text("This capture has no transcript yet.")
          .font(.bodyText)
          .foregroundStyle(Color.onSurfaceMuted)
      }
    }
  }
}
