import AppKit

/// Copying the newest capture from any app.
extension CaptureModel {
  /// Whichever one is open, and whatever the search finds.
  private var latestCapture: Capture? { captures.max { $0.startedAt < $1.startedAt } }

  /// Why a copy of the latest capture would hold nothing. Nil when it holds something.
  var emptyCopyReason: String? {
    guard let capture = latestCapture else {
      return isListUnreadable ? "Keetra can't read your captures" : "There are no captures to copy"
    }
    if transcriptStep(of: capture) != nil, !capture.entries.contains(where: \.isText) {
      return "Your recording has no text to copy yet"
    }
    guard capture.entries.isEmpty else { return nil }
    return capture.damagedFiles.isEmpty
      ? "Your latest capture has nothing to copy yet"
      : "Your latest capture is damaged, so it can't be copied"
  }

  /// Copies what the latest capture's copy button would copy, once `obstacle` finds none. `take` puts the
  /// text on the pasteboard and returns whether that worked. Returns whether it was copied: `feedback` or
  /// a notice says why not.
  func copyLatest(take: (String) -> Bool) -> Bool {
    // The capture is read again, because `markdown` saves a name that is still being typed.
    guard let latest = latestCapture, let markdown = markdown(of: latest),
      let capture = capture(latest.id)
    else { return false }
    guard take(markdown) else {
      feedback = Feedback(kind: .refused("The clipboard didn't take the copy"))
      return false
    }
    feedback = Feedback(
      kind: isAddingFiles(to: capture.id)
        ? .copiedWhatIsReady
        : transcriptStep(of: capture) != nil
          ? .copiedTextSoFar : .copied(capture.excerpt.heading))
    return true
  }
}

extension Entry {
  fileprivate var isText: Bool {
    switch content {
    case .transcript, .note: true
    case .file, .screenshot, .star: false
    }
  }
}

extension NSPasteboard {
  /// Replaces what it holds. Returns false when it refuses the text.
  func take(_ text: String) -> Bool {
    clearContents()
    return setString(text, forType: .string)
  }
}
