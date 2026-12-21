import AppKit
import Testing

@testable import Keetra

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

/// Receives a quit event in place of AppKit, which would quit the test run.
@MainActor
private final class QuitReceiver: NSObject {
  var isForSystem: Bool?

  @objc func receive(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
    isForSystem = NSApp.isQuittingForSystem
  }
}

@MainActor
@Test(arguments: [nil, kAEReallyLogOut])
func onlyAQuitWithAReasonIsForTheSystem(reason: OSType?) throws {
  let receiver = QuitReceiver()
  let manager = NSAppleEventManager.shared()
  let testClass = AEEventClass(0x4B45_4554)
  let quit = AEEventID(kAEQuitApplication)
  manager.setEventHandler(
    receiver, andSelector: #selector(QuitReceiver.receive), forEventClass: testClass,
    andEventID: quit)
  defer { manager.removeEventHandler(forEventClass: testClass, andEventID: quit) }

  let event = NSAppleEventDescriptor(
    eventClass: testClass, eventID: quit, targetDescriptor: nil,
    returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
  if let reason {
    event.setAttribute(
      NSAppleEventDescriptor(enumCode: reason), forKeyword: AEKeyword(kAEQuitReason))
  }
  var raw = try #require(event.aeDesc).pointee
  var reply = AppleEvent()
  manager.dispatchRawAppleEvent(
    &raw, withRawReply: &reply, handlerRefCon: UnsafeMutableRawPointer(bitPattern: 1)!)
  #expect(receiver.isForSystem == (reason != nil))
}
