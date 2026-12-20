import Foundation
import Testing

@testable import Keetra

@Test(arguments: [(9.94, "0:10"), (3599.4, "59:59"), (3599.7, "1:00:00")])
func durationRoundsToWholeSeconds(seconds: TimeInterval, text: String) {
  #expect(Capture.Audio.saved(duration: seconds).summary == text)
}
