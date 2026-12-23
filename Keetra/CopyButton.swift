import AppKit
import SwiftUI

/// Copies the capture as Markdown, and says so for 2 seconds.
struct CopyButton: View {
  let model: CaptureModel
  let capture: Capture
  /// The Markdown the pasteboard took last. Nil 2 seconds later.
  @Binding var copied: String?

  var body: some View {
    Button(action: copy) {
      Label {
        SteadyText(text: isCopied ? "Copied" : title, widest: title)
      } icon: {
        DoneSymbol(name: "doc.on.doc", isDone: isCopied)
      }
    }
    .buttonStyle(ControlButtonStyle(kind: .primary))
    .disabled(capture.entries.isEmpty)
    // VoiceOver reads it as the button's hint.
    .help(hint)
    .task(id: copied) {
      guard copied != nil, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      copied = nil
    }
  }

  /// False once a copy would hold something else than the last one.
  var isCopied: Bool { copied.map { $0 == capture.markdown(root: capture.folder) } ?? false }

  var title: String {
    if model.isAddingFiles(to: capture.id) { return "Copy what's ready" }
    return isTranscriptPending ? "Copy text so far" : "Copy as Markdown"
  }

  /// What the copy doesn't have yet.
  var hint: String {
    switch (model.isAddingFiles(to: capture.id), isTranscriptPending) {
    case (true, true):
      "The files still being added and the final transcript aren't in the copy yet."
    case (true, false): "The files still being added aren't in the copy yet."
    case (false, true): "The final transcript isn't in the copy yet."
    case (false, false): "Files and screenshots are pasted as paths on this Mac."
    }
  }

  private var isTranscriptPending: Bool { model.transcriptStep(of: capture) != nil }

  func copy() {
    guard let markdown = model.markdown(of: capture) else { return }
    NSPasteboard.general.clearContents()
    guard NSPasteboard.general.setString(markdown, forType: .string) else {
      NSSound.beep()
      return
    }
    copied = markdown
    AccessibilityNotification.Announcement("Copied").post()
  }
}

/// The text of a button that changes for a moment. A button that gets narrower gives the heading beside it
/// more room, and a heading that then needs one line less moves the timeline.
struct SteadyText: View {
  let text: String
  let widest: String

  var body: some View {
    Text(widest).hidden().overlay(alignment: .leading) {
      Text(text).fixedSize().contentTransition(.opacity).animation(.feedback, value: text)
    }
  }
}

/// The symbol of a button, with a check mark in its place once the action has worked. The check mark
/// takes the symbol's room, because `SteadyText` can't keep the button's width alone.
struct DoneSymbol: View {
  let name: String
  let isDone: Bool

  var body: some View {
    Image(systemName: name)
      .opacity(isDone ? 0 : 1)
      .overlay { Image(systemName: "checkmark").opacity(isDone ? 1 : 0) }
      .animation(.feedback, value: isDone)
  }
}
