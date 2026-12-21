import SwiftUI

struct ProblemNotice: View {
  let problem: CaptureModel.Problem
  let dismiss: () -> Void
  @Environment(\.openURL) private var openURL

  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(problem.title).font(.titleText)
        ViewThatFits(in: .vertical) {
          advice
          ScrollView { advice }.frame(minHeight: 38)
        }
        if problem == .microphoneRefused {
          Button("Open Microphone Settings") { openURL(Self.microphoneSettings) }
            .buttonStyle(CapsuleButtonStyle(kind: .primary))
            .padding(.top, 8)
        } else if problem == .screenRecordingAsked || problem == .screenRecordingRefused {
          Button("Open Screen Recording Settings") { openURL(.screenRecordingSettings) }
            .buttonStyle(CapsuleButtonStyle(kind: .primary))
            .padding(.top, 8)
        }
      }
      Spacer(minLength: 0)
      Button(action: dismiss) {
        Image(systemName: "xmark")
          .accessibilityLabel("Dismiss")
          .frame(width: 28, height: 28)
          .contentShape(.rect)
      }
      .buttonStyle(.borderless)
      .help("Dismiss")
      // Keeps the icon in line with the title, and the notice as high as without the larger target.
      .padding(-6)
    }
    .padding(16)
    .background(Color.surface, in: .rect(cornerRadius: 12))
    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.outlineStrong) }
  }

  private var advice: some View {
    Text(problem.advice).font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private static let microphoneSettings = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
}

extension URL {
  static let screenRecordingSettings = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
}

extension CaptureModel.Problem {
  var title: String {
    switch self {
    case .microphoneRefused: "Keetra can't use the microphone"
    case .noMicrophone: "No microphone found"
    case .cannotStart: "Recording didn't start"
    case .nothingRecorded: "Nothing was recorded"
    case .recordingInterrupted: "Recording stopped early"
    case .cannotSave: "This capture isn't finished"
    case .cannotReadCaptures: "Keetra can't read your captures"
    case .cannotAddNote: "Your note wasn't added"
    case .cannotEditTranscript, .correctionDropped: "Your correction wasn't saved"
    case .cannotAddFiles(let reasons):
      reasons.count == 1 ? "A file wasn't added" : "\(reasons.count) files weren't added"
    case .cannotExport: "The folder wasn't exported"
    case .screenRecordingAsked: "Keetra needs Screen Recording to take screenshots"
    case .screenRecordingRefused: "Keetra can't take screenshots"
    case .cannotAddScreenshot: "Your screenshot wasn't added"
    case .cannotStar: "The star wasn't added"
    case .hotkeysTaken(let byTheMac, []):
      byTheMac.count == 1 ? "Your Mac uses \(byTheMac[0].label)" : "Your Mac uses Keetra's hotkeys"
    case .hotkeysTaken([], let byAnotherApp) where byAnotherApp.count == 1:
      "Another app uses \(byAnotherApp[0].label)"
    case .hotkeysTaken: "Keetra's hotkeys are taken"
    case .cannotSearch: "Search isn't working"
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
      "The microphone stopped responding. Everything up to then is kept."
    case .cannotSave:
      """
      Keetra couldn't write to its folder. Check that your disk has free space before you quit, or \
      the transcript can be lost.
      """
    case .cannotReadCaptures:
      "Check that you can open Library/Application Support/Keetra in Finder, then reopen Keetra."
    case .cannotAddNote:
      "Check that your disk has free space, then add it again. The rest of the capture is kept."
    case .cannotEditTranscript(let time, let startedAt):
      """
      It is at \(time.timestamp) in the capture from \
      \(startedAt.formatted(date: .abbreviated, time: .shortened)). Check that your disk has free \
      space, then save it again. The raw transcript is kept.
      """
    case .correctionDropped(let time, let startedAt):
      """
      It was at \(time.timestamp) in the capture from \
      \(startedAt.formatted(date: .abbreviated, time: .shortened)). A file of that capture is \
      missing or damaged, so its text can't be changed.
      """
    case .cannotAddFiles(let reasons):
      (reasons + ["The rest of the capture is kept."]).joined(separator: "\n")
    case .cannotExport(let reason): "\(reason) The capture itself is unchanged."
    case .screenRecordingAsked:
      """
      If macOS asks, click Allow, then quit and reopen Keetra. If it doesn't ask, turn on Keetra in \
      Screen & System Audio Recording settings. Recording your voice still works.
      """
    case .screenRecordingRefused:
      """
      Turn on Keetra in Screen & System Audio Recording settings, then quit and reopen Keetra. \
      Recording your voice still works.
      """
    case .cannotAddScreenshot:
      "Check that your disk has free space, then take it again. The rest of the capture is kept."
    case .cannotStar:
      "Check that your disk has free space, then star it again. The recording goes on."
    case .hotkeysTaken(let byTheMac, []):
      """
      A shortcut in System Settings › Keyboard › Keyboard Shortcuts already uses \
      \(byTheMac.map(\.label).formatted(.list(type: .and))). Turn it off, then reopen Keetra. \
      Or change the hotkey in Keetra › Settings › Hotkeys. Until then, use the buttons in the \
      floating bar.
      """
    case .hotkeysTaken([], let byAnotherApp) where byAnotherApp.count == 1:
      """
      Another app already uses \(byAnotherApp[0].label). Quit that app or change its shortcut, and \
      Keetra's works within about 10 seconds. Or change the hotkey in Keetra › Settings › Hotkeys. \
      Until then, use the buttons in the floating bar.
      """
    case .hotkeysTaken([], let byAnotherApp):
      """
      One or more other apps already use \
      \(byAnotherApp.map(\.label).formatted(.list(type: .and))). Quit them or change their \
      shortcuts, and each hotkey works in Keetra within about 10 seconds of becoming free. Or change \
      the hotkeys in Keetra › Settings › Hotkeys. Until then, use the buttons in the floating bar.
      """
    case .hotkeysTaken(let byTheMac, let byAnotherApp):
      """
      \(Self.hotkeysTaken(byTheMac: byTheMac, byAnotherApp: []).advice)
      \(Self.hotkeysTaken(byTheMac: [], byAnotherApp: byAnotherApp).advice)
      """
    case .cannotSearch:
      "Check that your disk has free space, then reopen Keetra. Your captures are unchanged."
    }
  }
}
