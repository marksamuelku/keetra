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
      LevelBars(model: model, count: CaptureModel.levelCount, height: 24)
      Text(model.recordedTime.timestamp)
        .font(.timer)
        .accessibilityLabel("Recording time")
        .accessibilityValue(model.recordedTime.timestamp)
    }
    .fixedSize()
  }
}

/// The newest levels, at most `CaptureModel.levelCount` of them.
struct LevelBars: View {
  let model: CaptureModel
  let count: Int
  let height: CGFloat

  var body: some View {
    HStack(spacing: 2) {
      ForEach(0..<count, id: \.self) { index in
        let place = model.levels.count - count + index
        let level = place < 0 ? 0 : model.levels[place]
        Capsule().fill(Color.recording)
          .frame(width: 3, height: 3 + (height - 3) * CGFloat(level))
      }
    }
    .frame(height: height)
    .accessibilityHidden(true)
  }
}
