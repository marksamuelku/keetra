import AppKit
import SwiftUI

/// Copies the capture as Markdown, and says so for 2 seconds.
struct CopyButton: View {
  let model: CaptureModel
  let capture: Capture
  @Binding var isCopied: Bool

  var body: some View {
    Button(isCopied ? "Copied" : title, systemImage: "doc.on.doc", action: copy)
      .buttonStyle(ControlButtonStyle(kind: .primary))
      .disabled(capture.entries.isEmpty)
      // Or it would say that the final transcript is copied.
      .onChange(of: title) { isCopied = false }
      .task(id: isCopied) {
        guard isCopied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
        isCopied = false
      }
  }

  var title: String {
    model.transcriptStep(of: capture) == nil ? "Copy as Markdown" : "Copy text so far"
  }

  func copy() {
    guard let markdown = model.markdown(of: capture) else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(markdown, forType: .string)
    isCopied = true
    AccessibilityNotification.Announcement("Copied").post()
  }
}
