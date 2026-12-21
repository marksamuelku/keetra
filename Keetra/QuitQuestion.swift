import AppKit

/// What Keetra asks before a quit loses audio or text.
extension CaptureModel {
  var quitQuestion: String {
    isRecording ? "Stop recording and quit Keetra?" : "Quit before the transcript is done?"
  }
  var quitButton: String { isRecording ? "Stop and Quit" : "Quit" }

  var quitMessage: String {
    let message =
      switch quitRisk {
      case .wholeRecording:
        "No text is saved yet, and Keetra doesn't save audio. This recording will be lost."
      case .endOfRecording:
        """
        The text saved so far is kept. Keetra doesn't save audio, so the rest of this recording \
        will be lost.
        """
      case .finalTranscript:
        """
        Keetra doesn't save audio, so anything not transcribed yet will be lost. Text already in \
        the capture is kept.
        """
      case .unsavedText:
        """
        Keetra couldn't save some of the text, so it can be lost. Before you quit, check that your \
        disk has free space and that no capture is marked as damaged. Keetra doesn't save audio, so \
        anything not transcribed yet will be lost.
        """
      case nil: ""
      }
    guard quitLosesEarlierRecordings else { return message }
    return message
      + " Earlier recordings still wait for their transcript. Their audio will be lost too"
      + (hasUnsavedText ? ", and text that Keetra couldn't save can be lost." : ".")
  }

  /// Asks in an alert of its own, which shows on every desktop. Bringing the window's Space forward
  /// instead doesn't work for a quit from outside Keetra, such as from the Dock: macOS can refuse it.
  func confirmsQuitOnThisSpace() -> Bool {
    let alert = NSAlert()
    alert.messageText = quitQuestion
    alert.informativeText = quitMessage
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: quitButton).hasDestructiveAction = true
    alert.window.collectionBehavior = .canJoinAllSpaces
    return alert.runModal() == .alertSecondButtonReturn
  }
}
