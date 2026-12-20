import SwiftUI

/// The speech model's state, at the bottom of the list.
struct SpeechModelStatus: View {
  let status: SpeechModel.Status
  let retry: () -> Void

  var body: some View {
    switch status {
    case .unloaded:
      Label("Parakeet unloaded", systemImage: "moon")
        .font(.mono)
        .foregroundStyle(Color.onSurfaceMuted)
        .help("It loads again when you record.")
    case .ready:
      Label("Parakeet ready", systemImage: "checkmark.circle")
        .font(.mono)
        .foregroundStyle(Color.accent)
    case .downloading, .preparing, .failed:
      VStack(alignment: .leading, spacing: 8) {
        Text(status == .failed ? "Parakeet didn't download" : status.progressLabel).font(.mono)
        if status == .failed {
          Text("Check your internet connection and free disk space.").font(.bodySmall)
          Button("Try again", action: retry).buttonStyle(CapsuleButtonStyle(kind: .record))
        } else {
          SpeechModelProgress(status: status)
        }
      }
      .pendingCard()
    }
  }
}

/// Says why a saved capture has no final transcript yet.
struct PendingBanner: View {
  let step: CaptureModel.TranscriptStep
  let modelStatus: SpeechModel.Status
  let retry: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      switch step {
      case .waitingForModel where modelStatus == .failed:
        Text("Audio saved — Parakeet didn't download")
        Button("Try again", action: retry).buttonStyle(CapsuleButtonStyle(kind: .record))
      case .waitingForModel:
        Text(
          modelStatus == .preparing
            ? "Audio saved — will transcribe once Parakeet is ready"
            : "Audio saved — will transcribe once Parakeet finishes downloading")
        SpeechModelProgress(status: modelStatus)
        Text(modelStatus.progressLabel).font(.mono.monospacedDigit())
      case .waitingForOtherCaptures:
        Text("Audio saved — will transcribe after your other captures")
      case .transcribing:
        Text("Transcribing the whole recording…")
        ProgressView().progressViewStyle(.linear).tint(Color.pending)
          .accessibilityLabel("Transcribing")
      case .failed:
        Text("The final transcript didn't finish. The audio file is still in the capture's folder.")
        Button("Transcribe again", action: retry)
          .buttonStyle(CapsuleButtonStyle(kind: .record))
      }
    }
    .font(.bodyText)
    .pendingCard()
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
    .accessibilityLabel(status == .preparing ? "Preparing Parakeet" : "Parakeet download")
  }
}

extension SpeechModel.Status {
  fileprivate var progressLabel: String {
    if case .downloading(let fraction) = self {
      // Rounded down, so it never says 100% before the download has ended.
      "Downloading Parakeet \(Int(fraction * 100))%"
    } else {
      "Preparing Parakeet…"
    }
  }
}

extension View {
  fileprivate func pendingCard() -> some View {
    foregroundStyle(Color.onPendingContainer)
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.pendingContainer, in: .rect(cornerRadius: 8))
      // The card is light in both appearances, so the controls on it must be too.
      .environment(\.colorScheme, .light)
  }
}
