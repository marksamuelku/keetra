import SwiftUI

struct RecordingBar: View {
  let start: Date
  let levels: [Float]
  let stop: () -> Void

  var body: some View {
    HStack(spacing: 16) {
      RecordingControls(start: start, levels: levels, stop: stop)
      Spacer(minLength: 0)
    }
    .padding(8)
    .background(Color.surface, in: .rect(cornerRadius: 12))
    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.outline) }
  }
}

/// Stop, the level bars and the timer.
struct RecordingControls: View {
  let start: Date
  let levels: [Float]
  let stop: () -> Void

  var body: some View {
    HStack(spacing: 16) {
      Button(action: stop) {
        Label {
          Text("Stop")
        } icon: {
          RoundedRectangle(cornerRadius: 2).fill(Color.recording).frame(width: 10, height: 10)
        }
      }
      .buttonStyle(CapsuleButtonStyle(kind: .record))
      HStack(spacing: 2) {
        ForEach(0..<CaptureModel.levelCount, id: \.self) { index in
          let missing = CaptureModel.levelCount - levels.count
          let level = index < missing ? 0 : levels[index - missing]
          Capsule().fill(Color.recording).frame(width: 3, height: 3 + 21 * CGFloat(level))
        }
      }
      .frame(height: 24)
      .accessibilityHidden(true)
      Text(start, style: .timer)
        .font(.mono.monospacedDigit())
        .accessibilityLabel("Recording time")
        .accessibilityValue(Text(start, style: .timer))
    }
  }
}
