import AppKit
import SwiftUI
import Testing

@testable import Keetra

// A click can block in AppKit for good, and CI then stops the job without naming the test.
@Suite(.timeLimit(.minutes(2)))
struct CaptureDetailTests {
  @Test func aScreenshotKeepsItsRowWhenTextArrivesAboveIt() {
    let text = Entry(time: 1, content: .transcript(text: "Hello."))
    let one = Entry(time: 2, content: .screenshot(path: "screenshots/one.png"))
    let two = Entry(time: 3, content: .screenshot(path: "screenshots/two.png"))

    let before = TimelineItem.items(of: [one, two]).map(\.id)
    let after = TimelineItem.items(of: [text, one, two]).map(\.id)

    #expect(Array(after.dropFirst()) == before)
    #expect(Set(after).count == 3)
  }

  /// A new screenshot takes the name of one that was deleted in Finder.
  @Test func screenshotsWithTheSameFileHaveTheirOwnRows() {
    let entries = [2, 7].map {
      Entry(time: $0, content: .screenshot(path: "screenshots/Screenshot.png"))
    }

    let items = TimelineItem.items(of: entries)

    #expect(Set(items.map(\.id)).count == 2)
    #expect(items.map(\.screenshotIndex) == [0, 1])
  }

  /// A long capture makes each view update slow, so a key can arrive between two of them.
  @MainActor
  @Test func aKeyTypedAsSoonAsALineOpensGoesToItsEnd() async throws {
    let lines = (1...300).map {
      Entry(time: TimeInterval($0), content: .transcript(text: "Hello."))
    }
    let (model, window, _) = try await openCapture(lines)
    defer { window.close() }

    for _ in 0..<10 {
      let editor = try await openLine(of: model, in: window)
      try press("!", keyCode: 18, in: window)
      try await Task.sleep(for: .milliseconds(50))

      #expect(editor.string == "Hello.!")
      // As ⌘A does.
      editor.selectAll(nil)
      try await Task.sleep(for: .milliseconds(50))
      #expect(editor.selectedRange() == NSRange(location: 0, length: 7))
      model.cancelTranscriptEdit()
      while window.firstResponder is NSTextView { try await Task.sleep(for: .milliseconds(5)) }
    }
  }

  @MainActor
  @Test func returnKeepsTheCaretWhenTheCorrectionCannotBeSaved() async throws {
    let (model, window, capture) = try await openCapture([
      Entry(time: 1, content: .transcript(text: "Hello."))
    ])
    defer { window.close() }
    let entries = capture.folder.appending(path: "entries.json").path
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: entries)
    defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: entries) }
    let editor = try await openLine(of: model, in: window)
    try press("!", keyCode: 18, in: window)
    try await Task.sleep(for: .milliseconds(50))
    editor.setSelectedRange(NSRange(location: 2, length: 0))

    for (typed, submit) in [("Hea", ("\r", 36)), ("Heab", ("\u{3}", 76))] {
      try press(submit.0, keyCode: UInt16(submit.1), in: window)
      try press(String(typed.suffix(1)), keyCode: 0, in: window)
      try await Task.sleep(for: .milliseconds(100))
      #expect((window.firstResponder as? NSTextView)?.string == typed + "llo.!")
    }
    #expect(model.transcriptDraft == "Heabllo.!" && model.problem != nil)
  }

  @MainActor
  @Test func aNewLineInACorrectionHasTheSpacingOfTheOthers() async throws {
    let (model, window, _) = try await openCapture([
      Entry(time: 1, content: .transcript(text: "Hello."))
    ])
    defer { window.close() }
    let editor = try await openLine(of: model, in: window)

    // As Option-Return does.
    editor.insertNewlineIgnoringFieldEditor(nil)
    for letter in ["N", "e", "w"] {
      try press(letter, keyCode: 45, in: window)
      try await Task.sleep(for: .milliseconds(50))
    }

    let text = try #require(editor.textStorage)
    #expect(text.string == "Hello.\nNew")
    for index in 0..<text.length {
      let style = text.attribute(.paragraphStyle, at: index, effectiveRange: nil)
      #expect((style as? NSParagraphStyle)?.lineSpacing == bodyLineSpacing, "character \(index)")
    }
  }

  /// All fields of a window share one text view.
  @MainActor
  @Test(arguments: ["One\nTwo", "Hello."])
  func theNoteFieldIsLeftAloneAfterACorrection(note: String) async throws {
    let (model, window, capture) = try await openCapture([
      Entry(time: 1, content: .transcript(text: "Hello."))
    ])
    defer { window.close() }
    window.contentView = NSHostingView(
      rootView: VStack(spacing: 0) {
        TextField("Note", text: .constant(note), axis: .vertical).textFieldStyle(.plain)
        CaptureDetail(model: model, capture: capture, isNarrow: false)
      })
    let editor = try await openLine(of: model, in: window)
    try await Task.sleep(for: .milliseconds(100))

    try click(NSPoint(x: 1, y: window.contentLayoutRect.height - 8), in: window)
    try await Task.sleep(for: .milliseconds(200))

    #expect(window.firstResponder === editor)
    let text = try #require(editor.textStorage)
    #expect(text.string == note)
    #expect(editor.selectedRange() == NSRange(location: 0, length: 0))
    for index in 0..<text.length {
      let style = text.attribute(.paragraphStyle, at: index, effectiveRange: nil)
      #expect((style as? NSParagraphStyle)?.lineSpacing ?? 0 == 0, "character \(index)")
    }
  }

  @MainActor
  @Test(arguments: [(8, CGSize(width: 8, height: 8)), (400, CGSize(width: 236, height: 236))])
  func aPreviewIsNotLargerThanItsImage(pixels: Int, size: CGSize) async throws {
    let image = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    try #require(bitmap.representation(using: .png, properties: [:])).write(to: image)
    defer { try? FileManager.default.removeItem(at: image) }
    let view = NSHostingView(
      rootView: Thumbnail(image: image, maxSize: CGSize(width: 236, height: 320), radius: 8))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSView()
    window.contentView?.addSubview(view)
    window.orderBack(nil)
    defer { window.close() }

    // The placeholder is wider than it is high.
    for _ in 0..<200 where view.fittingSize != size {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(view.fittingSize == size)
  }

  @MainActor
  @Test(arguments: [false, true])
  func aSearchScrollsToTheFirstMatch(isOpenBefore: Bool) async throws {
    let lines = (1...300).map {
      Entry(
        time: TimeInterval($0),
        content: .transcript(text: [200, 250].contains($0) ? "A needle." : "Hello."))
    }
    let (model, window, _) = try await openCapture(lines, search: isOpenBefore ? "" : "needle")
    defer { window.close() }
    if isOpenBefore {
      try await Task.sleep(for: .milliseconds(300))
      model.search.find("needle")
    }

    try await waitForScroll(in: window)
    // The bottom of the line that starts 12 pt below the compact header, which is 49 pt high. A line is
    // 19 pt high, so one that is partly covered ends above the click.
    for _ in 0..<200 where model.transcriptEdit == nil {
      try click(NSPoint(x: 200, y: window.contentLayoutRect.height - 77), in: window)
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect(model.transcriptEdit?.time == 200)
  }

  /// AppKit gives the pointer only to what is inside the scroll view's document. Outside it, a button
  /// can be seen, and pressed with Accessibility, but not clicked. A search puts the full header there for
  /// a moment, also when there is nothing to scroll.
  @MainActor
  @Test(arguments: ["", "hello"])
  func theFullHeadersButtonsTakeAPress(search: String) async throws {
    let (_, window, _) = try await openCapture(
      [Entry(time: 1, content: .transcript(text: "Hello."))], search: search)
    defer { window.close() }
    // As the app's window: the header is 12 pt under its 32 pt high title bar.
    window.styleMask.insert(.fullSizeContentView)
    try await Task.sleep(for: .milliseconds(600))
    let view = try #require(window.contentView)
    // In the copy button, between its text and its end, 34 pt from the edge.
    let (x, top) = (view.bounds.width - 41, CGFloat(61))
    func color() throws -> NSColor? {
      let bitmap = try bitmap(of: view)
      let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
      return bitmap.colorAt(x: Int(x * scale), y: Int(top * scale))
    }
    let atRest = try color()

    try send(.leftMouseDown, at: NSPoint(x: x, y: view.bounds.height - top), to: window)
    for _ in 0..<100 where try color() == atRest { try await Task.sleep(for: .milliseconds(10)) }

    #expect(try color() != atRest)
    // Released elsewhere, so the person's clipboard stays as it is.
    try send(.leftMouseDragged, at: NSPoint(x: 100, y: 20), to: window)
    try send(.leftMouseUp, at: NSPoint(x: 100, y: 20), to: window)
  }

  /// The full header starts 12 pt under the 32 pt high title bar, whatever its heading's height is.
  @MainActor
  @Test(arguments: ["Hello.", "A sentence that needs more than one line when it is a heading."])
  func theCompactHeaderComesOnceTheWindowCutsTheFullOne(first: String) async throws {
    let lines = (1...30).map {
      Entry(time: TimeInterval($0), content: .transcript(text: $0 == 1 ? first : "Hello."))
    }
    let (_, window, _) = try await openCapture(lines)
    defer { window.close() }
    // As the app's window: the timeline goes on behind the title bar.
    window.styleMask.insert(.fullSizeContentView)
    try await Task.sleep(for: .milliseconds(300))
    let view = try #require(window.contentView)
    let scrollView = try #require(view.firstScrollView)
    let document = try #require(scrollView.documentView)
    func textEnd() -> Double { document.convert(document.bounds, to: view).maxY }
    let textEndAtRest = textEnd()

    for (distance, isCompact) in [(42.0, false), (46, true), (42, false)] {
      scrollView.scroll(to: distance - scrollView.contentInsets.top)
      try await expectCompactHeader(isCompact, over: scrollView, "scrolled by \(distance) pt")
      // The timeline's margin comes and goes with the compact header, but the text stays.
      for _ in 0..<100 where textEnd() != textEndAtRest - distance {
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(textEnd() == textEndAtRest - distance)
      if isCompact {
        // The space from the compact header to the entries, where a longer full header ends.
        let bitmap = try bitmap(of: view)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        let colors = Set(
          (82..<130).flatMap { y in
            (0..<50).map { x in
              bitmap.colorAt(x: Int(CGFloat(x) * scale), y: Int(CGFloat(y) * scale))
            }
          })
        #expect(colors.count == 1, "the full header shows")
      }
    }
  }

  /// The notice is above the timeline, so its lower edge cuts the header, and not the window's edge.
  @MainActor
  @Test func theCompactHeaderComesOnceANoticeCutsTheFullOne() async throws {
    let (model, window, capture) = try await openCapture(
      (1...60).map { Entry(time: TimeInterval($0), content: .transcript(text: "Hello.")) })
    defer { window.close() }
    window.styleMask.insert(.fullSizeContentView)
    window.setContentSize(NSSize(width: 600, height: 700))
    model.selection = capture.id
    let view = NSHostingView(
      rootView: CapturePane(model: model).environment(GlobalHotkeys()))
    window.contentView = view
    try await Task.sleep(for: .milliseconds(300))
    let scrollView = try #require(view.firstScrollView)
    func waitForLayout(after change: () -> Void) async throws {
      let frame = scrollView.convert(scrollView.bounds, to: view)
      change()
      for _ in 0..<200 where scrollView.convert(scrollView.bounds, to: view) == frame {
        try await Task.sleep(for: .milliseconds(10))
      }
    }
    let (record, star) = (Hotkey.record.defaultKeys, Hotkey.star.defaultKeys)

    scrollView.scroll(to: 120 - scrollView.contentInsets.top)
    try await expectCompactHeader(true, over: scrollView, "no notice")
    try await waitForLayout { model.showTakenHotkeys(byTheMac: [], byAnotherApp: [record]) }
    try await expectCompactHeader(true, over: scrollView, "a notice appears")
    try await waitForLayout { model.showTakenHotkeys(byTheMac: [star], byAnotherApp: [record]) }
    try await expectCompactHeader(true, over: scrollView, "the notice grows")
    // The full header starts 12 pt under the notice.
    for (distance, isCompact) in [(10.0, false), (14, true), (10, false), (20, true)] {
      scrollView.scroll(to: distance - scrollView.contentInsets.top)
      try await expectCompactHeader(
        isCompact, over: scrollView, "a notice, scrolled by \(distance) pt")
    }
    // The window's edge doesn't cut the header yet at 20 pt.
    try await waitForLayout { model.dismissProblem() }
    try await expectCompactHeader(false, over: scrollView, "the notice is dismissed")
  }

  /// The scroll stops with the end of the full header still in view.
  @MainActor
  @Test(arguments: ["A needle.", "A needle in a sentence that needs two lines as a heading."])
  func aSearchForTheFirstEntryShowsTheCompactHeader(first: String) async throws {
    let lines = (1...300).map {
      Entry(time: TimeInterval($0), content: .transcript(text: $0 == 1 ? first : "Hello."))
    }
    let (model, window, _) = try await openCapture(lines, search: "needle")
    defer { window.close() }

    try await waitForScroll(in: window)
    for _ in 0..<200 where model.transcriptEdit == nil {
      try click(NSPoint(x: 200, y: window.contentLayoutRect.height - 77), in: window)
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(model.transcriptEdit?.time == 1)
    #expect(try hasCompactCopyButton(over: #require(window.contentView?.firstScrollView)))
  }

  @MainActor
  @Test func aSearchThatWorksAgainLeavesTheTimelineWhereThePersonScrolled() async throws {
    let (model, window, capture) = try await openCapture(
      (1...300).map {
        Entry(
          time: TimeInterval($0), content: .transcript(text: $0 == 200 ? "A needle." : "Hello."))
      })
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(300))
    let clip = try #require(window.contentView?.firstScrollView).contentView
    func search(_ query: String) async throws {
      await model.search.answer(to: query)
      try await Task.sleep(for: .milliseconds(300))
    }
    try await search("needle")
    let match = clip.bounds.minY
    clip.enclosingScrollView?.scroll(to: 500)
    // A folder in the index's place, so it can't be opened.
    let index = capture.folder.appending(path: "../../Search.sqlite").standardizedFileURL
    try FileManager.default.removeItem(at: index)
    try FileManager.default.createDirectory(
      at: index.appending(path: "in the way"), withIntermediateDirectories: true)
    try await search("needle")
    try #require(model.search.matches == nil)

    try FileManager.default.removeItem(at: index)
    try await search("needle")

    try #require(model.search.matches?.ids.count == 1)
    #expect(clip.bounds.minY == 500)
    // Typed again, the same words are a new search.
    try await search("")
    try await search("needle")
    #expect(clip.bounds.minY == match)
  }

  /// The label beside the heading would make it wrap, and the text below would move.
  @MainActor
  @Test(arguments: [
    (600.0, false, "Checkout notes.", 46), (400, true, "Checkout notes of today.", 115),
  ])
  func theOutsideSearchLabelMovesAndCoversNothing(
    width: Double, isNarrow: Bool, first: String, buttonsEnd: Int
  ) async throws {
    let (model, window, capture) = try await openCapture([
      Entry(time: 1, content: .transcript(text: first))
    ])
    defer { window.close() }
    window.setContentSize(NSSize(width: width, height: 300))
    let view = NSHostingView(
      rootView: CaptureDetail(model: model, capture: capture, isNarrow: isNarrow))
    window.contentView = view
    try await Task.sleep(for: .milliseconds(300))
    let before = try bitmap(of: view)

    await model.search.answer(to: "zebra")
    try await Task.sleep(for: .milliseconds(300))

    let after = try bitmap(of: view)
    let scale = CGFloat(after.pixelsWide) / view.bounds.width
    let changedRows = (0..<300).filter { y in
      (0..<Int(width)).contains { x in
        let (x, y) = (Int(CGFloat(x) * scale), Int(CGFloat(y) * scale))
        return before.colorAt(x: x, y: y) != after.colorAt(x: x, y: y)
      }
    }
    // Only the label's own, between the buttons and the line under the header.
    let first = try #require(changedRows.first)
    let last = try #require(changedRows.last)
    #expect(first >= buttonsEnd && last < buttonsEnd + 24)
  }

  /// A slow Mac draws the timeline first, so the scroll has no fixed time.
  @MainActor
  private func waitForScroll(in window: NSWindow) async throws {
    for _ in 0..<200 where window.contentView?.firstScrollView == nil {
      try await Task.sleep(for: .milliseconds(10))
    }
    let timeline = try #require(window.contentView?.firstScrollView)
    try await expectCompactHeader(true, over: timeline, "the search has scrolled")
    // The timeline's margin can move the text once more before the window draws.
    try await Task.sleep(for: .milliseconds(100))
  }

  @MainActor
  private func expectCompactHeader(
    _ isCompact: Bool, over timeline: NSScrollView, _ step: Comment
  ) async throws {
    for _ in 0..<100 where try hasCompactCopyButton(over: timeline) != isCompact {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(try hasCompactCopyButton(over: timeline) == isCompact, step)
  }

  /// Looks for the button's colour at its leading edge, before its icon. The rest of the row is grey, and
  /// the full header's button is above that point when this is asked.
  @MainActor
  private func hasCompactCopyButton(over timeline: NSScrollView) throws -> Bool {
    let view = try #require(timeline.window?.contentView)
    let bitmap = try bitmap(of: view)
    let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
    let top = max(view.safeAreaInsets.top, timeline.convert(timeline.bounds, to: view).minY)
    let color = bitmap.colorAt(x: Int(404 * scale), y: Int((top + 39) * scale))
    return try #require(color).saturationComponent > 0.3
  }

  @MainActor
  private func bitmap(of view: NSView) throws -> NSBitmapImageRep {
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return bitmap
  }

  @MainActor
  @Test func aSearchThatDoesNotFindTheOpenCaptureLeavesItInPlace() async throws {
    let lines = (1...300).map {
      Entry(time: TimeInterval($0), content: .transcript(text: $0 == 200 ? "A needle." : "Hello."))
    }
    let (model, window, _) = try await openCapture(lines)
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(300))

    await model.search.answer(to: "needle zebra")

    // The header stays at the top, and takes no click.
    for _ in 0..<50 {
      try click(NSPoint(x: 200, y: window.contentLayoutRect.height - 10), in: window)
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(model.transcriptEdit == nil)
  }

  @MainActor
  private func openCapture(
    _ lines: [Entry], search query: String = ""
  ) async throws -> (CaptureModel, NSWindow, Capture) {
    let store = CaptureStore(
      root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
    _ = try store.saveTranscript(lines, to: store.create(startedAt: .now))
    let model = CaptureModel(
      store: store, speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: SystemMicrophone(), firstAudioLimit: .seconds(1))
    await model.load()
    await model.search.answer(to: query)
    let capture = try #require(model.captures.first)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
      rootView: CaptureDetail(model: model, capture: capture, isNarrow: false))
    window.orderBack(nil)
    return (model, window, capture)
  }

  /// Returns as soon as the line has the focus.
  @MainActor
  private func openLine(of model: CaptureModel, in window: NSWindow) async throws -> NSTextView {
    for _ in 0..<200 where model.transcriptEdit == nil {
      for y in stride(from: 20, to: 280, by: 8) where model.transcriptEdit == nil {
        try click(NSPoint(x: 200, y: y), in: window)
      }
      try await Task.sleep(for: .milliseconds(5))
    }
    for _ in 0..<2000 where !(window.firstResponder is NSTextView) {
      try await Task.sleep(for: .milliseconds(1))
    }
    return try #require(window.firstResponder as? NSTextView)
  }

  /// Sent to the window itself, so the person's pointer doesn't move.
  @MainActor
  private func click(_ point: NSPoint, in window: NSWindow) throws {
    let events = try [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { type in
      try #require(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }
    // Before macOS 27, a text view handles the press until it finds the release in the queue.
    NSApp.postEvent(events[1], atStart: true)
    window.sendEvent(events[0])
    if let release = NSApp.nextEvent(
      matching: .leftMouseUp, until: nil, inMode: .default, dequeue: true)
    {
      window.sendEvent(release)
    }
  }

  @MainActor
  private func send(_ type: NSEvent.EventType, at point: NSPoint, to window: NSWindow) throws {
    window.sendEvent(
      try #require(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
  }

  @MainActor
  private func press(
    _ key: String, keyCode: UInt16, in window: NSWindow
  ) throws {
    window.sendEvent(
      try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
          keyCode: keyCode)))
  }
}

extension NSView {
  fileprivate var firstScrollView: NSScrollView? {
    self as? NSScrollView ?? subviews.lazy.compactMap(\.firstScrollView).first
  }
}

extension NSScrollView {
  fileprivate func scroll(to y: CGFloat) {
    contentView.scroll(to: NSPoint(x: 0, y: y))
    reflectScrolledClipView(contentView)
  }
}
