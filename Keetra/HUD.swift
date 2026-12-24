import AppKit
import SwiftUI

/// The line at rest, and the capsule while it is open.
struct HUD: View {
  let state: HUDState
  let resize: (CGSize) -> Void
  let hide: (Bool) -> Void

  var body: some View {
    let model = state.model
    Group {
      if state.isOpen {
        HUDCapsule(model: model, edge: state.edge)
      } else {
        HUDLine(model: model, edge: state.edge)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(model.isRecording ? "Keetra, recording" : "Keetra, not recording")
    .fixedSize()
    .onGeometryChange(for: CGSize.self, of: \.size, action: resize)
    .foregroundStyle(Color.onSurface)
    .tint(Color.accent)
    // Or it would be in the person's screenshot.
    .onChange(of: model.isTakingScreenshot) { hide(model.isTakingScreenshot) }
    .task(id: model.feedback?.id) {
      guard let feedback = model.feedback else { return }
      AccessibilityNotification.Announcement(feedback.text).post()
      guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      model.feedback = nil
    }
    .task(id: state.isOfferEnding) {
      guard state.isOfferEnding, (try? await Task.sleep(for: state.offerTime)) != nil else {
        return
      }
      model.dismissStoppedCapture()
    }
    .onChange(of: model.hudStatus) { _, status in announce(status) }
    .onChange(of: model.problem?.title, initial: true) { _, title in announce(title) }
  }

  private func announce(_ text: String?) {
    if let text { AccessibilityNotification.Announcement(text).post() }
  }
}

private struct HUDLine: View {
  let model: CaptureModel
  let edge: HUDPosition.Edge
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Group {
      if model.isRecording, !reduceMotion {
        line.phaseAnimator([1, 0.55]) { line, opacity in
          line.opacity(opacity)
        } animation: { _ in
          .easeInOut(duration: 1.4)
        }
      } else {
        line
      }
    }
    .padding(edge.isVertical ? .vertical : .horizontal, 5)
    .padding(edge.isVertical ? .horizontal : .vertical, 7)
    // Barely visible, because a click goes through what is fully transparent.
    .background(Color.black.opacity(0.01))
    // The buttons it opens into. VoiceOver has no pointer to open them with.
    .accessibilityRepresentation {
      edge.stack(spacing: 0) {
        if model.isRecording {
          StopButton(model: model)
          StarButton(model: model)
        } else {
          RecordButton(model: model)
        }
        ScreenshotButton(model: model)
      }
      // From a button's 28 pt to the 19 pt of the line, or VoiceOver's frames leave the screen.
      .scaleEffect(19 / 28, anchor: .topLeading)
    }
  }

  private var line: some View {
    Capsule()
      .fill(model.isRecording ? Color.recording : Color.surfaceCard)
      .frame(width: edge.isVertical ? 5 : 56, height: edge.isVertical ? 56 : 5)
      .background { Capsule().fill(Color.outlineStrong).padding(-1) }
  }
}

private struct HUDCapsule: View {
  let model: CaptureModel
  let edge: HUDPosition.Edge

  var body: some View {
    edge.stack(spacing: 3) {
      if model.isRecording {
        StopButton(model: model)
        LevelBars(model: model, count: 5, height: 16).padding(.horizontal, 2)
        HUDTime(model: model, isVertical: edge.isVertical)
        Rectangle()
          .fill(Color.outline)
          .frame(width: edge.isVertical ? 16 : 1, height: edge.isVertical ? 1 : 16)
          .padding(edge.isVertical ? .vertical : .horizontal, 3)
        StarButton(model: model)
      } else {
        RecordButton(model: model)
      }
      ScreenshotButton(model: model)
    }
    .imageScale(.large)
    .padding(5)
    .background(Color.surfaceCard, in: .capsule)
    .capsuleBorder(.outline)
  }
}

extension HUDPosition.Edge {
  fileprivate func stack(spacing: CGFloat, @ViewBuilder content: () -> some View) -> some View {
    let layout =
      isVertical
      ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
    return layout(content)
  }
}

extension View {
  /// On macOS 26, a border over buttons takes the clicks across the middle of the capsule.
  fileprivate func capsuleBorder(_ color: Color) -> some View {
    overlay { Capsule().strokeBorder(color).allowsHitTesting(false) }
  }
}

/// On its own, because the time changes many times a second.
private struct HUDTime: View {
  let model: CaptureModel
  let isVertical: Bool

  var body: some View {
    let time = model.recordedTime.timestamp
    Group {
      if isVertical {
        // An hour-long time is wider than the capsule, so its seconds go on a second line.
        Text(time.count > 5 ? "\(time.dropLast(3))\n\(time.suffix(3))" : time)
          .font(.monoSmall)
          .multilineTextAlignment(.center)
          .fixedSize()
          .frame(width: 28)
          .padding(.vertical, 4)
      } else {
        Text(time).font(.mono).padding(.horizontal, 4)
      }
    }
    .accessibilityLabel("Recording time")
    .accessibilityValue(time)
  }
}

/// What shows beside the capsule: a problem until it is dismissed, what the person's last action did,
/// and the latest transcript text.
struct HUDMessages: View {
  let state: HUDState
  let resize: (CGSize) -> Void

  var body: some View {
    VStack(spacing: 8) {
      if !state.isDragging {
        if let problem = state.model.problem { ProblemLine(problem: problem, state: state) }
        if let feedback = state.model.feedback {
          FeedbackLine(feedback: feedback)
        } else if let status = state.model.hudStatus {
          StatusLine(status: status, state: state)
        }
        if state.isOpen, let latestText {
          Text(latestText)
            .font(.bodySmall)
            .foregroundStyle(Color.onSurfaceMuted)
            .frame(width: 190, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.medium))
            .overlay {
              RoundedRectangle(cornerRadius: Radius.medium).strokeBorder(Color.outline)
            }
        }
      }
    }
    .fixedSize()
    .onGeometryChange(for: CGSize.self, of: \.size, action: resize)
    .foregroundStyle(Color.onSurface)
    .tint(Color.accent)
  }

  private var latestText: String? {
    state.model.recordingCapture?.latestTranscript?.ending(maxLength: 80)
  }
}

extension Capture {
  var latestTranscript: String? {
    guard case .transcript(let text)? = entries.last(where: \.isTranscript)?.content else {
      return nil
    }
    return text
  }
}

extension String {
  /// The last whole words, about three lines of the HUD's panel. `truncationMode` cuts only the last
  /// line of a text, and keeps its start.
  func ending(maxLength: Int) -> String {
    guard count > maxLength else { return self }
    let end = suffix(maxLength)
    return "…" + (end.firstIndex(of: " ").map { end[end.index(after: $0)...] } ?? end)
  }
}

/// A capsule of its own, with room for buttons after the text.
private struct MessageLine<Symbol: View, Buttons: View>: View {
  let text: String
  let border: Color
  @ViewBuilder let symbol: Symbol
  @ViewBuilder let buttons: Buttons

  var body: some View {
    HStack(spacing: 8) {
      symbol.accessibilityHidden(true)
      Text(text).font(.titleText).lineLimit(1)
      // Or a button whose title changes can wrap in a panel that was measured with it on one line.
      buttons.fixedSize()
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .background(Color.surfaceCard, in: .capsule)
    .capsuleBorder(border)
  }
}

private struct DismissButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "xmark")
        .accessibilityLabel("Dismiss")
        .frame(width: 28, height: 28)
        .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .help("Dismiss")
    .padding(.trailing, -12)
  }
}

private struct FeedbackLine: View {
  let feedback: CaptureModel.Feedback

  var body: some View {
    MessageLine(text: feedback.text, border: .outline) {
      switch feedback.kind {
      case .recording: Circle().fill(Color.recording).frame(width: 10, height: 10)
      case .starred: Image(systemName: "star.fill").foregroundStyle(Color.accent)
      case .screenshot: Image(systemName: "camera.viewfinder")
      case .copied, .copiedTextSoFar, .copiedWhatIsReady: Image(systemName: "doc.on.doc")
      case .refused: Image(systemName: "info.circle")
      }
    } buttons: {
    }
  }
}

/// Follows a recording that starts, and one that has stopped until its transcript can be pasted.
private struct StatusLine: View {
  let status: String
  let state: HUDState
  @State private var copied: String?

  var body: some View {
    let model = state.model
    let capture = model.phase == .idle ? model.stoppedCapture : nil
    let hasFailed =
      capture.flatMap(model.transcriptStep).map {
        $0 == .failed || ($0 == .waitingForModel && model.speech.status == .failed)
      } ?? false
    MessageLine(text: status, border: .outline) {
      if hasFailed {
        Image(systemName: "exclamationmark.triangle")
      } else if model.isStoppedCaptureDone {
        if capture?.latestTranscript == nil {
          Image(systemName: "info.circle")
        } else {
          Image(systemName: "checkmark.circle").foregroundStyle(Color.accent)
        }
      } else {
        ProgressView().controlSize(.small)
      }
    } buttons: {
      if let capture {
        if hasFailed {
          Button("Show") {
            model.selection = capture.id
            state.showMainWindow()
          }
          .buttonStyle(ControlButtonStyle(kind: .secondary))
          .help("Show how to try again in the Keetra window")
        }
        if !capture.entries.isEmpty {
          CopyButton(model: model, capture: capture, copied: $copied)
        }
        DismissButton(action: model.dismissStoppedCapture)
      }
    }
  }
}

/// The main window's notice can be behind the app the person works in, so the HUD names it too.
private struct ProblemLine: View {
  let problem: CaptureModel.Problem
  let state: HUDState

  var body: some View {
    MessageLine(text: problem.title, border: .outlineStrong) {
      Image(systemName: "exclamationmark.triangle")
    } buttons: {
      if case .silentMicrophone = problem {
        SoundSettingsButton()
      } else {
        Button("Show", action: state.showMainWindow)
          .buttonStyle(ControlButtonStyle(kind: .primary))
          .help("Show what to do in the Keetra window")
          .padding(.trailing, isCorrectionDropped ? -8 : 0)
      }
      // Dismissing deletes the text of a closed correction, and only the window can copy it.
      if !isCorrectionDropped { DismissButton(action: state.model.dismissProblem) }
    }
  }

  private var isCorrectionDropped: Bool {
    if case .correctionDropped = problem { true } else { false }
  }
}

private struct RecordButton: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys

  var body: some View {
    Button {
      Task { await model.record() }
    } label: {
      Circle().fill(Color.recording).frame(width: 11, height: 11).accessibilityLabel("Record")
    }
    .buttonStyle(IconButtonStyle())
    .disabled(!model.hudOffersRecording)
    .help(
      model.phase == .idle && !model.hudOffersRecording
        ? "You can record once Parakeet is ready" : hotkeys.tooltip("Record", for: .record))
  }
}

private struct StopButton: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys

  var body: some View {
    Button {
      Task { await model.stop() }
    } label: {
      RoundedRectangle(cornerRadius: 3)
        .fill(Color.recording)
        .frame(width: 11, height: 11)
        .accessibilityLabel("Stop")
    }
    .buttonStyle(IconButtonStyle())
    .help(hotkeys.tooltip("Stop", for: .record))
  }
}

private struct StarButton: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys

  var body: some View {
    let hasJustStarred = model.feedback?.kind == .starred
    Button {
      model.star()
    } label: {
      Image(systemName: hasJustStarred ? "star.fill" : "star")
        .foregroundStyle(hasJustStarred ? Color.accent : Color.onSurface)
        .accessibilityLabel("Star this moment")
    }
    .buttonStyle(IconButtonStyle())
    .help(hotkeys.tooltip("Star this moment", for: .star))
  }
}

private struct ScreenshotButton: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys

  var body: some View {
    Button {
      Task { await model.takeScreenshot() }
    } label: {
      Image(systemName: "camera.viewfinder").accessibilityLabel("Take a screenshot")
    }
    .buttonStyle(IconButtonStyle())
    .disabled(model.additionTarget == nil || model.isTakingScreenshot)
    .help(
      model.obstacle(to: .screenshot, hotkeys: hotkeys)
        ?? hotkeys.tooltip("Take a screenshot", for: .screenshot))
  }
}
