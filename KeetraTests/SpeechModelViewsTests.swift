import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct SpeechModelViewsTests {
  /// The capture list gives the status less height than it needs when the window is small.
  @Test func aFailedDownloadKeepsItsAdviceWithTooLittleHeight() {
    let status = NSHostingController(rootView: SpeechModelStatus(status: .failed) {})

    let full = status.sizeThatFits(in: CGSize(width: 244, height: 1000))
    let short = status.sizeThatFits(in: CGSize(width: 244, height: 10))

    #expect(short.height == full.height)
  }
}
