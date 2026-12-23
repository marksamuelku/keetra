import Foundation

/// What the HUD says about a person's last action, so they don't need the main window for it.
extension CaptureModel {
  /// What just happened, or why a hotkey did nothing. The HUD shows it for 2 seconds.
  struct Feedback {
    enum Kind: Equatable {
      case recording
      case starred
      /// Has the capture's heading, unless the screenshot went into the recording.
      case screenshot(in: String?)
      case refused(String)
    }

    /// Two stars in a row are two of these.
    let id = UUID()
    let kind: Kind

    var text: String {
      switch kind {
      case .recording: "Recording"
      case .starred: "Starred"
      case .screenshot(nil): "Screenshot added"
      case .screenshot(let heading?):
        "Screenshot added to “\(heading.count > 40 ? "\(heading.prefix(40))…" : heading)”"
      case .refused(let reason): reason
      }
    }
  }

  /// The recording that is starting, or the capture that Stop offers to copy. Nil when there is neither.
  var hudStatus: String? {
    switch phase {
    case .starting: "Starting the microphone…"
    // Takes a moment, and the final pass follows.
    case .saving: TranscriptStep.transcribing.title(speech.status)
    case .idle:
      stoppedCapture.map { capture in
        if let step = transcriptStep(of: capture) { return step.title(speech.status) }
        return capture.entries.contains(where: \.isTranscript)
          ? "Your transcript is ready" : "Keetra heard no words in this recording"
      }
    case .loading, .recording: nil
    }
  }

  /// Whether the stopped capture has everything it will get, so the HUD can close.
  var isStoppedCaptureDone: Bool {
    phase == .idle && stoppedCapture.map { transcriptStep(of: $0) == nil } ?? false
  }

  /// Why the hotkey can't do anything now. Nil when it can.
  func obstacle(to hotkey: Hotkey) -> String? {
    let canAct =
      switch hotkey {
      case .record: phase == .idle || isRecording
      case .screenshot: additionTarget != nil
      case .star: isRecording
      }
    if canAct { return nil }
    switch phase {
    case .loading: return "Keetra is still reading your captures"
    case .starting: return "The microphone is still starting"
    case .saving: return "Keetra is still saving your recording"
    case .idle, .recording:
      if hotkey == .star { return "Start recording to star a moment" }
      return selectedCapture == nil
        ? "Open a capture or start recording to add a screenshot"
        : "This capture is damaged, so nothing can be added to it"
    }
  }
}
