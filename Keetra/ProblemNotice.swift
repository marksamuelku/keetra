import SwiftUI

struct ProblemNotice: View {
  let problem: CaptureModel.Problem
  @Environment(\.openURL) private var openURL

  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(problem.title).font(.titleText)
        Text(problem.advice).font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
      }
      Spacer(minLength: 0)
      if problem == .microphoneRefused {
        Button("Open Microphone Settings") { openURL(Self.microphoneSettings) }
          .buttonStyle(CapsuleButtonStyle(kind: .primary))
      }
    }
    .padding(16)
    .background(Color.surface, in: .rect(cornerRadius: 12))
    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.outlineStrong) }
  }

  private static let microphoneSettings = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
}

extension CaptureModel.Problem {
  fileprivate var title: String {
    switch self {
    case .microphoneRefused: "Keetra can't use the microphone"
    case .noMicrophone: "No microphone found"
    case .cannotStart: "Recording didn't start"
    case .nothingRecorded: "Nothing was recorded"
    case .recordingInterrupted: "Recording stopped early"
    case .cannotSave: "This capture isn't finished"
    case .cannotRecover: "An interrupted capture isn't finished"
    case .cannotReadCaptures: "Keetra can't read your captures"
    }
  }

  fileprivate var advice: String {
    switch self {
    case .microphoneRefused: "Turn on Keetra in Microphone settings, then click Record again."
    case .noMicrophone: "Connect a microphone, then click Record again."
    case .cannotStart: "Check that your disk has free space, then click Record again."
    case .nothingRecorded:
      "No sound reached Keetra. Check the input in Sound settings, then click Record again."
    case .recordingInterrupted:
      "The microphone or the disk stopped responding. Everything up to then is kept."
    case .cannotSave, .cannotRecover:
      "The audio is safe in its folder. Free up disk space, then reopen Keetra to try again."
    case .cannotReadCaptures:
      "Check that you can open Library/Application Support/Keetra in Finder, then reopen Keetra."
    }
  }
}
