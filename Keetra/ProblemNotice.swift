import SwiftUI

struct ProblemNotice: View {
  let problem: CaptureModel.Problem
  let dismiss: () -> Void
  /// Not a flag, because the notice of another correction can take this one's place.
  @State private var copiedText: String?
  @AppStorage(SettingsView.paneKey) private var settingsPane = SettingsView.Pane.general
  @Environment(\.openSettings) private var openSettings

  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(problem.title).font(.titleText)
        ViewThatFits(in: .vertical) {
          advice
          ScrollView { advice }.frame(minHeight: 38)
        }
        if case .permissionRefused(let permission) = problem {
          Button("Open \(permission.name) Settings", action: permission.openSettings)
            .buttonStyle(ControlButtonStyle(kind: .primary))
            .padding(.top, 8)
        }
        if case .silentMicrophone = problem { SoundSettingsButton().padding(.top, 8) }
        if case .hotkeysTaken = problem {
          Button("Open Hotkey Settings") {
            settingsPane = .hotkeys
            openSettings()
          }
          .buttonStyle(ControlButtonStyle(kind: .primary))
          .padding(.top, 8)
        }
        if case .correctionDropped(_, _, let text) = problem {
          Button(copiedText == text ? "Copied" : "Copy Your Text") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copiedText = text
            AccessibilityNotification.Announcement("Copied").post()
          }
          .buttonStyle(ControlButtonStyle(kind: .primary))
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
    .background(Color.surface, in: .rect(cornerRadius: Radius.large))
    .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(Color.outlineStrong) }
  }

  private var advice: some View {
    Text(problem.advice).font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct SoundSettingsButton: View {
  @Environment(\.openURL) private var openURL

  var body: some View {
    Button("Open Sound Settings") {
      openURL(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension?input")!)
    }
    .buttonStyle(ControlButtonStyle(kind: .primary))
  }
}

extension CaptureModel.Problem {
  var title: String {
    switch self {
    case .permissionRefused(.microphone): "Keetra can't use the microphone"
    case .noMicrophone: "No microphone found"
    case .cannotStart: "Recording didn't start"
    case .cannotMakeCapture: "Keetra couldn't make a new capture"
    case .nothingRecorded: "Nothing was recorded"
    case .silentMicrophone(let input):
      "No sound from \(input.map { "“\($0)”" } ?? "your microphone")"
    case .recordingInterrupted: "Recording stopped early"
    case .cannotSave: "This capture isn't finished"
    case .cannotReadCaptures: "Keetra can't read your captures"
    case .cannotAddNote: "Your note wasn't added"
    case .cannotEditTranscript, .correctionDropped: "Your correction wasn't saved"
    case .cannotAddFiles(let reasons):
      reasons.count == 1 ? "A file wasn't added" : "\(reasons.count) files weren't added"
    case .cannotExport: "The folder wasn't exported"
    case .cannotRename: "The name wasn't saved"
    case .cannotMoveToTrash: "The capture wasn't moved to the Trash"
    case .permissionRefused(.screenRecording): "Keetra can't take screenshots"
    case .cannotAddScreenshot: "Your screenshot wasn't added"
    case .cannotStar: "The star wasn't added"
    case .hotkeysTaken(let byTheMac, []):
      byTheMac.count == 1 ? "Your Mac uses \(byTheMac[0].label)" : "Your Mac uses Keetra's hotkeys"
    case .hotkeysTaken([], let byAnotherApp) where byAnotherApp.count == 1:
      "Another app uses \(byAnotherApp[0].label)"
    case .hotkeysTaken: "Keetra's hotkeys are taken"
    }
  }

  private static let restoreEntries =
    "The capture's entries.json file is missing, damaged or locked. Restore it from a backup"

  fileprivate var advice: String {
    switch self {
    case .permissionRefused(.microphone):
      "Turn on Keetra in Microphone settings, then click Record again."
    case .noMicrophone: "Connect a microphone, then click Record again."
    case .cannotStart: "Check that your disk has free space, then click Record again."
    case .cannotMakeCapture: "Check that your disk has free space, then try again."
    case .nothingRecorded:
      "No sound reached Keetra. Check the input in Sound settings, then click Record again."
    case .silentMicrophone:
      """
      Keetra is recording, but it has heard nothing yet. Check that the microphone isn't muted, or \
      choose another input in Sound settings. Keetra doesn't save audio, so what it can't hear is lost.
      """
    case .recordingInterrupted:
      "The microphone stopped responding. Everything up to then is kept."
    case .cannotSave(.otherCapture), .cannotAddNote(.otherCapture),
      .cannotEditTranscript(_, _, .otherCapture), .cannotRename(.otherCapture),
      .cannotAddScreenshot(.otherCapture), .cannotStar(.otherCapture):
      """
      Its folder was renamed in Finder, and another capture's folder now has its name. Give both \
      folders their old names back, then try again.
      """
    case .cannotSave(.damagedFile):
      """
      A file in its folder is missing, damaged or locked. Restore it from a backup before you quit, \
      or the transcript can be lost.
      """
    case .cannotSave(.cannotWrite):
      """
      Keetra couldn't write to its folder. Check that your disk has free space before you quit, or \
      the transcript can be lost.
      """
    case .cannotReadCaptures:
      "Check that you can open Library/Application Support/Keetra in Finder, then reopen Keetra."
    case .cannotAddNote(.damagedFile): "\(Self.restoreEntries), then add it again."
    case .cannotAddNote(.cannotWrite):
      "Check that your disk has free space, then add it again. The rest of the capture is kept."
    case .cannotEditTranscript(let time, let startedAt, .damagedFile):
      """
      It is at \(time.timestamp) in the capture from \
      \(startedAt.formatted(date: .abbreviated, time: .shortened)). \(Self.restoreEntries), then save \
      it again. The raw transcript is kept.
      """
    case .cannotEditTranscript(let time, let startedAt, .cannotWrite):
      """
      It is at \(time.timestamp) in the capture from \
      \(startedAt.formatted(date: .abbreviated, time: .shortened)). Check that your disk has free \
      space, then save it again. The raw transcript is kept.
      """
    case .correctionDropped(let time, let startedAt, _):
      """
      It was at \(time.timestamp) in the capture from \
      \(startedAt.formatted(date: .abbreviated, time: .shortened)). A file of that capture is \
      missing or damaged, so its text can't be changed. Copy what you typed to keep it.
      """
    case .cannotAddFiles(let reasons):
      (reasons + ["The rest of the capture is kept."]).joined(separator: "\n")
    case .cannotExport(let reason): "\(reason) The capture itself is unchanged."
    case .cannotRename(.damagedFile):
      """
      A file in the capture's folder is missing, damaged or locked. Restore it from a backup, then \
      rename the capture again.
      """
    case .cannotRename(.cannotWrite):
      """
      Check that your disk has free space, then rename the capture again. The name you typed is still \
      there.
      """
    case .cannotMoveToTrash(let reason): "\(reason) It is still in your list."
    case .permissionRefused(.screenRecording):
      """
      Turn on Keetra in Screen & System Audio Recording settings. If this message is still here \
      after that, quit and reopen Keetra. Recording your voice still works.
      """
    case .cannotAddScreenshot(.damagedFile): "\(Self.restoreEntries), then take it again."
    case .cannotAddScreenshot(.cannotWrite):
      "Check that your disk has free space, then take it again. The rest of the capture is kept."
    case .cannotStar(.damagedFile):
      "\(Self.restoreEntries), then star it again. The recording goes on."
    case .cannotStar(.cannotWrite):
      "Check that your disk has free space, then star it again. The recording goes on."
    case .hotkeysTaken(let byTheMac, []):
      """
      A shortcut in System Settings › Keyboard › Keyboard Shortcuts already uses \
      \(byTheMac.map(\.label).formatted(.list(type: .and))). Turn it off, or change the hotkey in \
      Keetra › Settings › Hotkeys. Until then, use the buttons that open from the \
      line at the edge of your screen.
      """
    case .hotkeysTaken([], let byAnotherApp) where byAnotherApp.count == 1:
      """
      Another app already uses \(byAnotherApp[0].label). Quit that app or change its shortcut, and \
      Keetra's works within about 10 seconds. Or change the hotkey in Keetra › Settings › Hotkeys. \
      Until then, use the buttons that open from the line at the edge of your screen.
      """
    case .hotkeysTaken([], let byAnotherApp):
      """
      One or more other apps already use \
      \(byAnotherApp.map(\.label).formatted(.list(type: .and))). Quit them or change their \
      shortcuts, and each hotkey works in Keetra within about 10 seconds of becoming free. Or change \
      the hotkeys in Keetra › Settings › Hotkeys. Until then, use the buttons that open from \
      the line at the edge of your screen.
      """
    case .hotkeysTaken(let byTheMac, let byAnotherApp):
      """
      \(Self.hotkeysTaken(byTheMac: byTheMac, byAnotherApp: []).advice)
      \(Self.hotkeysTaken(byTheMac: [], byAnotherApp: byAnotherApp).advice)
      """
    }
  }
}
