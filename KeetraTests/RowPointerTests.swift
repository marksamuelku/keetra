import AppKit
import SwiftUI
import Testing

@testable import Keetra

/// Hands the pointer's events to the list's own view, so the person's pointer doesn't move.
@MainActor
final class RowPointerTests {
  private let model: CaptureModel
  private let window: NSWindow
  private let view: RowPointerView
  private let scrollView: NSScrollView
  private var pressedRow: Capture.ID?

  init() async throws {
    let store = CaptureStore(
      root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
    // Noon, so the captures are all on the same day.
    let noon = Calendar.current.startOfDay(for: .now) - 12 * 3600
    for index in 0..<300 {
      _ = try store.saveTranscript(
        [Entry(time: 1, content: .transcript(text: index == 40 ? "A needle." : "Hello."))],
        to: store.create(startedAt: noon - TimeInterval(index)))
    }
    model = CaptureModel(
      store: store, speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: FakeMicrophone(), firstAudioLimit: .seconds(1))
    await model.load()
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 312, height: 600), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let content = NSHostingView(
      rootView: CaptureList(model: model).environment(GlobalHotkeys()))
    window.contentView = content
    window.orderBack(nil)
    var found: (RowPointerView, NSScrollView)?
    for _ in 0..<200 where found == nil {
      try await Task.sleep(for: .milliseconds(10))
      if let view = content.first(RowPointerView.self),
        let table = content.first(NSTableView.self), table.numberOfRows == 301,
        let scrollView = table.enclosingScrollView
      {
        found = (view, scrollView)
      }
    }
    (view, scrollView) = try #require(found)
  }

  isolated deinit { window.close() }

  @Test func theFillFollowsTheRowUnderAStillPointer() async throws {
    let captures = captures
    try move(toRow: 1)
    #expect(view.pointer.row == captures[0])

    let rowHeight = try table.rect(ofRow: 2).minY - table.rect(ofRow: 1).minY
    for step in 1...100 {
      scroll(to: CGFloat(step) * rowHeight)
      #expect(view.pointer.row == captures[step])
    }
  }

  @Test func aDayHeadingAndAPointerElsewhereHaveNoRow() throws {
    try move(toRow: 1)
    try move(toRow: 0)
    #expect(view.pointer.row == nil)

    try move(toRow: 1)
    view.mouseExited(with: try event(.mouseMoved, at: .zero))
    #expect(view.pointer.row == nil)
    scroll(to: 400)
    #expect(view.pointer.row == nil)
  }

  @Test func aSearchLeavesTheFillOnlyOnARowThatIsUnderThePointer() async throws {
    try move(toRow: 3)
    let before = view.pointer.row

    await model.search.answer(to: "needle")
    try await wait { view.pointer.row != before }
    #expect(view.pointer.row == nil)

    try move(toRow: 1)
    #expect(view.pointer.row == model.listedCaptures.first?.id)
    #expect(model.listedCaptures.count == 1)
  }

  @Test func aPressIsOnTheRowUntilTheRelease() async throws {
    try move(toRow: 2)
    // In a key window, the table keeps the run loop to itself until the release.
    RunLoop.main.add(
      Timer(timeInterval: 0.05, repeats: false) { [self] _ in
        MainActor.assumeIsolated {
          notePressedRow()
          if let release = try? event(.leftMouseUp, at: point(inRow: 2)) {
            NSApp.postEvent(release, atStart: false)
          }
        }
      }, forMode: .common)

    NSApp.sendEvent(try event(.leftMouseDown, at: point(inRow: 2)))
    notePressedRow()

    try await wait { !view.pointer.isPressed }
    #expect(pressedRow == captures[1])
  }

  private func notePressedRow() {
    if view.pointer.isPressed { pressedRow = view.pointer.row }
  }

  private func wait(until condition: () -> Bool) async throws {
    for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(condition())
  }

  /// In the order of the list.
  private var captures: [Capture.ID] {
    model.listedCaptures.sorted { $0.startedAt > $1.startedAt }.map(\.id)
  }

  private var table: NSTableView {
    get throws { try #require(scrollView.documentView as? NSTableView) }
  }

  private func move(toRow row: Int) throws {
    view.mouseMoved(with: try event(.mouseMoved, at: point(inRow: row)))
  }

  private func point(inRow row: Int) throws -> NSPoint {
    let frame = try table.rect(ofRow: row)
    return try table.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
  }

  private func scroll(to y: CGFloat) {
    scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
    scrollView.reflectScrolledClipView(scrollView.contentView)
  }

  private func event(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
    try #require(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }
}

extension NSView {
  fileprivate func first<View: NSView>(_ type: View.Type) -> View? {
    self as? View ?? subviews.lazy.compactMap { $0.first(type) }.first
  }
}
