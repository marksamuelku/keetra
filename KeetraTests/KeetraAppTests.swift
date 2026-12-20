import Foundation
import Testing

/// macOS kills an app that asks for the microphone without this text.
@Test func microphoneUsageDescriptionIsSet() {
  #expect(Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil)
}
