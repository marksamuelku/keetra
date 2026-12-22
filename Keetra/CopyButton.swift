import AppKit
import SwiftUI

/// Copies the capture as Markdown, and says so for 2 seconds.
struct CopyButton: View {
  let model: CaptureModel
  let capture: Capture
  @State private var isCopied = false

  var body: some View {
    let isFinal = model.transcriptStep(of: capture) == nil
    Button(
      isCopied ? "Copied" : isFinal ? "Copy as Markdown" : "Copy text so far",
      systemImage: "doc.on.doc"
    ) {
      guard let markdown = model.markdown(of: capture) else { return }
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(markdown, forType: .string)
      isCopied = true
      AccessibilityNotification.Announcement("Copied").post()
    }
    .buttonStyle(ControlButtonStyle(kind: .primary))
    .disabled(capture.entries.isEmpty)
    // Or it would say that the final transcript is copied.
    .onChange(of: isFinal) { isCopied = false }
    .task(id: isCopied) {
      guard isCopied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      isCopied = false
    }
  }
}
