import SwiftUI

/// What the speech model still needs before it can be used, or nothing.
struct SpeechModelStatus: View {
  let status: SpeechModel.Status
  let retry: () -> Void

  var body: some View {
    if !status.isUsable {
      VStack(alignment: .leading, spacing: 8) {
        Text(status == .failed ? "Parakeet didn't download" : status.progressLabel).font(.mono)
        if status == .failed {
          Text("Check your internet connection and free disk space.").font(.bodySmall)
          Button("Try again", action: retry).buttonStyle(ControlButtonStyle(kind: .secondary))
        } else {
          SpeechModelProgress(status: status)
        }
      }
      // The capture list above gives up its height first. Otherwise a small window cuts this text off.
      .fixedSize(horizontal: false, vertical: true)
      .pendingCard()
    }
  }
}

/// Says why a capture has no final transcript yet.
struct PendingBanner: View {
  let step: CaptureModel.TranscriptStep
  let modelStatus: SpeechModel.Status
  let retry: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      switch step {
      case .waitingForModel where modelStatus == .failed:
        Text(step.title(modelStatus))
        Button("Try again", action: retry).buttonStyle(ControlButtonStyle(kind: .secondary))
      case .waitingForModel:
        Text(step.title(modelStatus))
        SpeechModelProgress(status: modelStatus)
        Text(modelStatus.progressLabel).font(.mono.monospacedDigit())
      case .waitingForOtherCaptures:
        Text(step.title(modelStatus))
      case .transcribing:
        Text(step.title(modelStatus))
        ProgressView().progressViewStyle(.linear).tint(Color.pending)
          .accessibilityLabel("Transcribing")
      case .failed:
        Text("\(step.title(modelStatus)). You can try again until you quit Keetra.")
        Button("Transcribe again", action: retry)
          .buttonStyle(ControlButtonStyle(kind: .secondary))
      }
    }
    .font(.bodyText)
    .pendingCard()
  }
}

extension CaptureModel.TranscriptStep {
  func title(_ modelStatus: SpeechModel.Status) -> String {
    switch self {
    case .waitingForModel where modelStatus == .failed: "Parakeet didn't download"
    case .waitingForModel:
      modelStatus.isDownloading
        ? "Will transcribe once Parakeet finishes downloading"
        : "Will transcribe once Parakeet is ready"
    case .waitingForOtherCaptures: "Will transcribe after your other captures"
    case .transcribing: "Transcribing the whole recording…"
    case .failed: "The final transcript didn't finish"
    }
  }
}

private struct SpeechModelProgress: View {
  let status: SpeechModel.Status

  var body: some View {
    Group {
      if case .downloading(let fraction) = status {
        ProgressView(value: fraction)
      } else {
        ProgressView()
      }
    }
    .progressViewStyle(.linear)
    .tint(Color.pending)
    .accessibilityLabel(status.isDownloading ? "Parakeet download" : "Preparing Parakeet")
  }
}

extension SpeechModel.Status {
  fileprivate var isDownloading: Bool {
    if case .downloading = self { true } else { false }
  }

  fileprivate var progressLabel: String {
    switch self {
    case .downloading(let fraction):
      // Rounded down, so it never says 100% before the download has ended.
      "Downloading Parakeet \(Int(fraction * 100))% of 464 MB"
    case .preparing: "Preparing Parakeet… This takes about 20 seconds."
    case .unloaded, .loading, .ready, .failed: "Preparing Parakeet…"
    }
  }
}

extension View {
  fileprivate func pendingCard() -> some View {
    foregroundStyle(Color.onPendingContainer)
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.pendingContainer, in: .rect(cornerRadius: Radius.large))
  }
}
