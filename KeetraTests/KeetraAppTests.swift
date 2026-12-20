import AppKit
import Testing

/// macOS kills an app that asks for the microphone without this text.
@Test func microphoneUsageDescriptionIsSet() {
  #expect(Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil)
}

@Test func appIconIsSet() {
  #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "AppIcon")
}

/// Only a template image takes the colour the interface gives it.
@Test func markIsATemplateImage() throws {
  let mark = try #require(NSImage(named: "KeetraMark"))
  #expect(mark.isTemplate)
  #expect(mark.size == NSSize(width: 18, height: 18))
}
