import SwiftUI

/// Stop, the level bars and the timer. It reads the levels and the time itself, because they change
/// many times a second and the views around it don't.
struct RecordingControls: View {
  let model: CaptureModel

  var body: some View {
    HStack(spacing: 14) {
      Button {
        Task { await model.stop() }
      } label: {
        Label {
          Text("Stop").font(.titleText)
        } icon: {
          RoundedRectangle(cornerRadius: 2).fill(Color.recording).frame(width: 10, height: 10)
        }
      }
      .buttonStyle(ControlButtonStyle(kind: .inset))
      HStack(spacing: 2) {
        ForEach(0..<CaptureModel.levelCount, id: \.self) { index in
          let missing = CaptureModel.levelCount - model.levels.count
          let level = index < missing ? 0 : model.levels[index - missing]
          Capsule().fill(Color.recording).frame(width: 3, height: 3 + 21 * CGFloat(level))
        }
      }
      .frame(height: 24)
      .accessibilityHidden(true)
      Text(model.recordedTime.timestamp)
        .font(.timer)
        .accessibilityLabel("Recording time")
        .accessibilityValue(model.recordedTime.timestamp)
    }
    .fixedSize()
  }
}
