import SwiftUI

struct CaptureDetail: View {
  let model: CaptureModel
  let capture: Capture

  /// The pane is too narrow for the full insets, and for things beside each other.
  let isNarrow: Bool
  /// Here, because the full and the compact header share it.
  @State private var copied: String?
  /// By the top edge of the window, or the lower edge of a notice above the timeline.
  @State private var isHeaderCut = false
  /// The scroll to what a search found. Nil again once it has had the time to end.
  @State private var scrollToMatch: Task<Void, Never>?
  /// What the timeline last scrolled for. A search that failed finds the same words again once it works,
  /// and the person can have scrolled on since.
  @State private var scrolledWords: SearchWords?

  var body: some View {
    let words = SearchWords(model.search.query)
    let foundWords = model.search.matches.map { SearchWords($0.query) }
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          Group {
            header
              .padding(.horizontal, isNarrow ? 16 : 34)
              .padding(.top, Self.headerTop)
              .padding(.bottom, 24)
            Rectangle().fill(Color.outline).frame(height: 1)
          }
          // It keeps its place, or the text would move.
          .opacity(showsCompactHeader ? 0 : 1)
          .accessibilityHidden(showsCompactHeader)
          timeline(marking: words)
            .padding(.horizontal, isNarrow ? 16 : 52)
            .padding(.vertical, 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id("timeline")
        // Takes back the margin below, so the text doesn't move when that comes and goes. The full header
        // is then outside the scroll view's document, where a click can't reach it, so both are there
        // only while the compact header is, and during a scroll that may bring it.
        .padding(.top, -scrollMargin)
      }
      .onScrollGeometryChange(for: Bool.self) { [scrollMargin] in
        $0.contentOffset.y > Self.headerTop - scrollMargin
      } action: {
        isHeaderCut = $1
      }
      // What a search or the keyboard scrolls to stops below the compact header.
      .contentMargins(.top, scrollMargin, for: .scrollContent)
      // Keeps the newest text in view, unless the person has scrolled up to read.
      .defaultScrollAnchor(isRecording ? .bottom : nil, for: .initialOffset)
      .defaultScrollAnchor(isRecording ? .bottom : nil, for: .sizeChanges)
      .onChange(of: capture.entries.count { !$0.isTranscript }) {
        // Not to the last entry: that stops above the bottom padding, and live text then no longer
        // stays in view.
        proxy.scrollTo("timeline", anchor: .bottom)
      }
      // Also when another search ends: the open capture can be the one that it finds.
      .onChange(of: foundWords, initial: true) {
        guard !isRecording, let foundWords, foundWords != scrolledWords,
          !model.isOutsideSearch(capture), let match = capture.bestMatch(for: foundWords)
        else { return }
        scrolledWords = foundWords
        scrollToMatch?.cancel()
        scrollToMatch = Task {
          // In the next update, because a capture that has just opened has no layout yet.
          proxy.scrollTo(TimelineItem.ID.position(match), anchor: .top)
          // SwiftUI scrolls some updates later and doesn't say when. If the margin has gone by then, the
          // match stops behind the compact header.
          try? await Task.sleep(for: .milliseconds(300))
          if !Task.isCancelled { scrollToMatch = nil }
        }
      }
      // Typed again, the same words are a new search.
      .onChange(of: words) { scrolledWords = nil }
      // Or the row would cover the scroll bar's top.
      .contentMargins(.top, showsCompactHeader ? CompactHeader.height : 0, for: .scrollIndicators)
      // Over the timeline: a row that takes room would move the text when it comes and goes.
      .overlay(alignment: .top) {
        if showsCompactHeader {
          CompactHeader(model: model, capture: capture, isNarrow: isNarrow, copied: $copied)
        }
      }
    }
  }

  private static let headerTop: CGFloat = 12
  private static let compactMargin = CompactHeader.height + 12

  private var scrollMargin: CGFloat {
    showsCompactHeader || scrollToMatch != nil ? Self.compactMargin : 0
  }

  private var showsCompactHeader: Bool { !isRecording && isHeaderCut }

  private var header: some View {
    let layout =
      isNarrow
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
      : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
    return layout {
      VStack(alignment: .leading, spacing: 4) {
        Text(isRecording ? "Recording" : capture.excerpt.heading)
          .font(.headlineLarge)
          // A text without punctuation is one sentence, however long it is.
          .lineLimit(2)
          .accessibilityAddTraits(.isHeader)
        HStack(spacing: 10) {
          Text(capture.startedAt, format: .dateTime.weekday(.wide).month().day().hour().minute())
            .font(.bodySmall)
          if !isRecording, let duration = capture.duration {
            Text("·").accessibilityHidden(true)
            Text(duration.timestamp).font(.mono)
          }
        }
        .foregroundStyle(Color.onSurfaceMuted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if !isRecording {
        CaptureActions(
          model: model, capture: capture, copied: $copied, isHidden: showsCompactHeader
        )
        // Takes no room, or the timeline would move when it comes and goes.
        .overlay(alignment: isNarrow ? .bottomLeading : .bottomTrailing) {
          if model.isOutsideSearch(capture) {
            OutsideSearchLabel()
              .visualEffect { label, proxy in label.offset(y: proxy.size.height + 4) }
          }
        }
      }
    }
  }

  private func timeline(marking words: SearchWords) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      if !capture.damagedFiles.isEmpty {
        DamageNotice(
          files: capture.damagedFiles, folder: capture.folder,
          isTranscriptPending: model.transcriptStep(of: capture) != nil)
      }
      if let step = model.transcriptStep(of: capture) {
        PendingBanner(step: step, modelStatus: model.speech.status) {
          Task { await model.retryTranscripts() }
        }
      } else if let hint {
        Text(hint).font(.bodyText).foregroundStyle(Color.onSurfaceMuted)
      }
      let screenshots = capture.screenshots
      ForEach(TimelineItem.items(of: capture.entries)) { item in
        EntryRow(
          model: model, capture: capture, entry: item.entry, words: words,
          screenshots: screenshots, screenshotIndex: item.screenshotIndex,
          hasJustArrived: isRecording && item.index == newestTranscript, isNarrow: isNarrow)
      }
    }
  }

  private var hint: String? {
    if isRecording { return capture.entries.isEmpty ? "Click Stop when you're done." : nil }
    // A damaged `capture.json` can't say whether there was a recording.
    if !capture.damagedFiles.isEmpty || capture.entries.contains(where: \.isTranscript) {
      return nil
    }
    if !capture.hasRecording {
      return capture.entries.isEmpty ? "Type a note, add files or take a screenshot." : nil
    }
    return capture.rawTranscript == nil
      ? """
      This capture has no transcript, because Keetra quit before it was made. Keetra doesn't save \
      audio, so it can't be made now.
      """
      : """
      Keetra heard no words in this recording. Check in System Settings › Sound that the right input \
      is chosen, isn't muted and is loud enough, then record again.
      """
  }

  private var newestTranscript: Int? { capture.entries.lastIndex(where: \.isTranscript) }
  private var isRecording: Bool { model.recordingCapture?.id == capture.id }
}

struct TimelineItem: Identifiable {
  enum ID: Hashable {
    case position(Int)
    case screenshot(index: Int)
  }

  let index: Int
  let entry: Entry
  /// The entry's place among the capture's screenshots. Nil for any other entry.
  let screenshotIndex: Int?

  /// A screenshot's row stays the same one when text arrives above it, or its thumbnail would lose
  /// the focus. Not by its file: a new screenshot can take the name of a deleted one.
  var id: ID { screenshotIndex.map(ID.screenshot) ?? .position(index) }

  static func items(of entries: [Entry]) -> [TimelineItem] {
    var screenshotCount = 0
    return entries.enumerated().map { index, entry in
      guard case .screenshot = entry.content else {
        return TimelineItem(index: index, entry: entry, screenshotIndex: nil)
      }
      defer { screenshotCount += 1 }
      return TimelineItem(index: index, entry: entry, screenshotIndex: screenshotCount)
    }
  }
}

private struct DamageNotice: View {
  let files: Set<Capture.DamagedFile>
  let folder: URL
  /// The recording's audio is only in memory then, so quitting loses it.
  let isTranscriptPending: Bool

  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.titleText)
        Text(advice).font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
        Button("Show in Finder") {
          // Not the file, which can be missing.
          NSWorkspace.shared.open(folder)
        }
        .buttonStyle(ControlButtonStyle(kind: .secondary))
        .padding(.top, 8)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.surface, in: .rect(cornerRadius: Radius.large))
    .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(Color.outlineStrong) }
  }

  private var title: String {
    if files.count > 1 {
      "Keetra can't read this capture's details"
    } else if files.contains(.metadata) {
      "Keetra can't read this capture's date and length"
    } else {
      "Keetra can't read this capture's timeline"
    }
  }

  private var advice: String {
    let names = files.map(\.rawValue).sorted().formatted(.list(type: .and))
    let damage = files.count > 1 ? "\(names) files are" : "\(names) file is"
    let states =
      files.contains(.entries) ? "missing, damaged or locked" : "damaged or locked"
    let date = files.contains(.metadata) ? ", so the date above is when its folder was created" : ""
    let restore = files.count > 1 ? "Restore the files" : "Restore the file"
    // Names no button: the pending banner below has a different one, or none, in each of its states.
    let next =
      isTranscriptPending
      ? """
      \(restore) from a backup. Don't quit Keetra until the final transcript is done, or it can be \
      lost.
      """ : "\(restore) from a backup, then reopen Keetra."
    let text =
      files.contains(.entries)
      ? " The capture.md file in the same folder may still have the text." : ""
    return """
      Its \(damage) \(states)\(date). You can't change this capture until that is fixed. \
      \(next)\(text)
      """
  }
}

/// Takes the full header's place once that is cut.
private struct CompactHeader: View {
  static let height: CGFloat = 49

  let model: CaptureModel
  let capture: Capture
  let isNarrow: Bool
  @Binding var copied: String?

  var body: some View {
    // Beside a narrow pane's heading, the label would leave it three letters.
    let layout =
      isNarrow
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
      : AnyLayout(HStackLayout(spacing: 12))
    HStack(spacing: 12) {
      layout {
        Text(capture.excerpt.heading)
          .font(.titleText)
          .lineLimit(1)
          .accessibilityAddTraits(.isHeader)
        if model.isOutsideSearch(capture) { OutsideSearchLabel() }
      }
      Spacer(minLength: 0)
      CopyButton(model: model, capture: capture, copied: $copied).fixedSize()
    }
    .padding(.horizontal, isNarrow ? 16 : 34)
    .frame(height: Self.height)
    .background(Color.surfaceCard)
    .overlay(alignment: .bottom) { Rectangle().fill(Color.outline).frame(height: 1) }
  }
}

private struct OutsideSearchLabel: View {
  var body: some View {
    Text("Outside search results")
      .font(.labelText)
      .foregroundStyle(Color.onSurfaceMuted)
      .fixedSize()
  }
}

private struct CaptureActions: View {
  let model: CaptureModel
  let capture: Capture
  @Binding var copied: String?
  /// Or the Tab key would reach the buttons behind the compact header. The menu bar still can export.
  let isHidden: Bool
  @State private var isExported = false

  var body: some View {
    let isExporting = model.exporting.contains(capture.id)
    let canExport = !isExporting && !model.isAddingFiles(to: capture.id)
    let copyButton = CopyButton(model: model, capture: capture, copied: $copied)
    HStack(spacing: 8) {
      Button(action: export) {
        Label {
          SteadyText(
            text: isExporting ? "Exporting…" : isExported ? "Exported" : "Export folder",
            widest: "Export folder")
        } icon: {
          DoneSymbol(name: "folder", isDone: isExported)
            .opacity(isExporting ? 0 : 1)
            .overlay { if isExporting { ProgressView().controlSize(.small) } }
        }
        .foregroundStyle(Color.onSurfaceMuted)
      }
      .buttonStyle(ControlButtonStyle(kind: .toolbar))
      .disabled(!canExport)
      copyButton
    }
    .disabled(isHidden)
    .fixedSize()
    .focusedSceneValue(
      \.openCapture,
      OpenCapture(
        capture: capture, copyTitle: copyButton.title,
        copy: capture.entries.isEmpty ? nil : { copyButton.copy() },
        export: canExport ? { export() } : nil)
    )
    .task(id: isExported) {
      guard isExported, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      isExported = false
    }
  }

  private func export() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.message = "Choose where to save a copy of this capture's folder."
    panel.prompt = "Export"
    Task {
      guard let directory = await model.choose(in: panel).first,
        await model.export(capture, to: directory)
      else { return }
      isExported = true
      AccessibilityNotification.Announcement("Exported").post()
    }
  }
}

struct Thumbnail: View {
  let image: URL
  let maxSize: CGSize
  let radius: CGFloat

  var body: some View {
    let isUnreadable = UnreadableScreenshots.shared.contains(image)
    FittedLayout(maxSize: maxSize) {
      Group {
        if isUnreadable {
          unreadable
        } else {
          AsyncImage(url: image) { image in
            ViewThatFits {
              image
              image.resizable().scaledToFit()
            }
          } placeholder: {
            Color.surface.aspectRatio(4 / 3, contentMode: .fit)
          }
        }
      }
      .clipShape(.rect(cornerRadius: radius))
      .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.outline) }
    }
    .help(isUnreadable ? Self.unreadableText : "")
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Self.unreadableText)
    .accessibilityHidden(!isUnreadable)
    // AsyncImage never fails on a missing file: it shows its placeholder for good.
    .task(id: image) { await UnreadableScreenshots.shared.check(image) }
  }

  private var unreadable: some View {
    Color.surface.aspectRatio(4 / 3, contentMode: .fit)
      .overlay {
        // The list's thumbnail has room only for the symbol.
        ViewThatFits {
          VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
            Text(Self.unreadableText).font(.bodySmall)
          }
          .padding(8)
          Image(systemName: "exclamationmark.triangle")
        }
        .foregroundStyle(Color.onSurfaceMuted)
      }
  }

  private static let unreadableText = "This screenshot can't be shown"
}

/// As large as its view gets within the limits. A flexible frame doesn't shrink to its view, and in a
/// scroll view it doesn't limit the height.
private struct FittedLayout: Layout {
  let maxSize: CGSize

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews[0].sizeThatFits(
      ProposedViewSize(
        width: min(proposal.width ?? .infinity, maxSize.width),
        height: min(proposal.height ?? .infinity, maxSize.height)))
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }
}

private struct EntryRow: View {
  let model: CaptureModel
  let capture: Capture
  let entry: Entry
  let words: SearchWords
  let screenshots: [URL]
  let screenshotIndex: Int?
  let hasJustArrived: Bool
  let isNarrow: Bool

  var body: some View {
    HStack(alignment: entry.isTranscript ? .firstTextBaseline : .center, spacing: 0) {
      if capture.hasRecording {
        Text(entry.time.timestamp)
          .font(.mono)
          .foregroundStyle(entry.content == .star ? Color.accent : Color.onSurfaceMuted)
          .frame(width: 64, alignment: .leading)
      }
      content
    }
  }

  @ViewBuilder private var content: some View {
    switch entry.content {
    case .transcript(let text):
      Group {
        if model.rawText(at: entry.time, in: capture) != nil {
          TranscriptText(
            model: model, capture: capture, time: entry.time, text: text, words: words)
        } else {
          Text(words.marked(in: text))
            .foregroundStyle(hasJustArrived ? Color.accent : Color.onSurface)
            .textSelection(.enabled)
        }
      }
      .font(.bodyText)
      .lineSpacing(bodyLineSpacing)
      .frame(maxWidth: 636, alignment: .leading)
    case .note(let text):
      VStack(alignment: .leading, spacing: 5) {
        Label("Typed note", systemImage: "square.and.pencil")
          .font(.actionText)
          .foregroundStyle(Color.accent)
        Text(words.marked(in: text))
          .font(.bodyText)
          .lineSpacing(bodyLineSpacing)
          .textSelection(.enabled)
      }
      .padding(.horizontal, 15)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.surfaceNote, in: .rect(cornerRadius: Radius.control))
    case .file(let path, let size):
      FileChip(
        file: capture.folder.appending(path: path),
        size: size?.formatted(.byteCount(style: .file)), words: words)
    case .screenshot(let path):
      screenshot(name: URL(filePath: path).lastPathComponent)
    case .star:
      Label("Starred", systemImage: "star.fill")
        .font(.actionText)
        .foregroundStyle(Color.accent)
    }
  }

  private func screenshot(name: String) -> some View {
    let layout =
      isNarrow
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 16))
    return layout {
      if let screenshotIndex {
        ScreenshotThumbnail(
          capture: capture.id, screenshots: screenshots, index: screenshotIndex)
      }
      VStack(alignment: .leading, spacing: 8) {
        Label("Screenshot", systemImage: "photo")
          .font(.actionText)
          .foregroundStyle(Color.onSurfaceMuted)
        Text(name).font(.mono).lineLimit(1).truncationMode(.middle).help(name)
      }
    }
  }
}

private struct TranscriptText: View {
  let model: CaptureModel
  let capture: Capture
  let time: TimeInterval
  let text: String
  let words: SearchWords
  @State private var editor = LineEditor()
  @State private var isHovered = false
  @FocusState private var isFocused: Bool

  var body: some View {
    if isEditing {
      // Takes the room of the displayed text, because a field makes none for the space between lines.
      // The space keeps an empty line's height.
      Text(model.transcriptDraft + " ")
        .hidden()
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
          GeometryReader { room in
            // Enough of its own lower lines to reach the last one, or clicks there would miss it.
            // It counts 19 pt for a line, and a single line is half a point higher.
            field.lineLimit(Int(((room.size.height - 1) / 19).rounded(.up))...)
          }
        }
        // Outside the text's frame, so the text doesn't move when editing starts.
        .overlay {
          RoundedRectangle(cornerRadius: Radius.small)
            .strokeBorder(
              isFocused ? Color(nsColor: .keyboardFocusIndicatorColor) : Color.outlineStrong,
              lineWidth: isFocused ? 3 : 1
            )
            .padding(-4)
        }
    } else {
      Button(action: edit) {
        Text(words.marked(in: text)).foregroundStyle(Color.onSurface)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background {
            if isHovered { Color.surface.clipShape(.rect(cornerRadius: Radius.small)).padding(-4) }
          }
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .onHover { isHovered = $0 }
      .accessibilityHint("Edits the text")
      .contextMenu {
        Button("Copy") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(text, forType: .string)
        }
        if text != model.rawText(at: time, in: capture) {
          Button("Restore Raw Text") { model.restoreRawText(at: time, in: capture) }
        }
      }
    }
  }

  private var field: some View {
    TextField("Transcript text", text: draft, axis: .vertical)
      .textFieldStyle(.plain)
      .accessibilityLabel("Transcript text")
      .focused($isFocused)
      .focusedValue(\.isTyping, true)
      .onSubmit(submit)
      // Return and the keypad's Enter. Left to AppKit, they select all of the text, and after a
      // failed save the next key would replace it.
      .onKeyPress(keys: [.return, "\u{3}"]) { press in
        // Option-Return adds a line, and an input method takes Return for the text it composes.
        guard !press.modifiers.contains(.option), editor.textView?.hasMarkedText() != true else {
          return .ignored
        }
        submit()
        return .handled
      }
      .onExitCommand { model.cancelTranscriptEdit() }
      .onChange(of: isFocused) { if !isFocused { finish() } }
      .onReceive(
        NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)
      ) { notification in
        // The note field posts this too.
        guard let textView = notification.object as? NSTextView, textView.isFieldEditor,
          // The text tells only which field opens: the note can have the same, and while a key is
          // handled, the selection changes before the draft does.
          editor.hasField
            ? editor.isEditing(in: textView) : textView.string == model.transcriptDraft
        else { return }
        editor.selectionChanged(in: textView)
      }
  }

  private var isEditing: Bool {
    model.transcriptEdit?.capture == capture.id && model.transcriptEdit?.time == time
  }

  private var draft: Binding<String> {
    Binding {
      model.transcriptDraft
    } set: {
      // A field can still write as it goes away, when another line is already being edited.
      if isEditing { model.transcriptDraft = $0 }
    }
  }

  private func edit() {
    model.startTranscriptEdit(at: time, text: text, in: capture)
    editor.open()
    // In the next update: asked for while the field is being added, SwiftUI drops the focus.
    DispatchQueue.main.async {
      isFocused = true
    }
  }

  private func submit() {
    if isEditing { model.submitTranscriptEdit() }
  }

  private func finish() {
    if isEditing { model.finishTranscriptEdit() }
  }
}

/// Gives the editor the line spacing of the displayed text, which `TextField` ignores, and puts the
/// caret at the end when a line opens. AppKit selects all of a field's text when it takes
/// the focus, and the next key would replace it. This acts inside AppKit's own change, because a key
/// can arrive before the next SwiftUI update.
@MainActor
private final class LineEditor {
  /// Until AppKit's select-all, so the person's own ⌘A still works.
  private var isOpening = false
  private(set) weak var textView: NSTextView?
  private weak var field: (any NSTextDelegate)?

  /// All fields of a window share one text view, and its delegate is the field that has it.
  func isEditing(in textView: NSTextView) -> Bool { textView.delegate === field }

  var hasField: Bool { field != nil }

  func open() {
    isOpening = true
    field = nil
  }

  func selectionChanged(in textView: NSTextView) {
    self.textView = textView
    field = textView.delegate
    let length = textView.string.utf16.count
    let style = NSMutableParagraphStyle()
    style.lineSpacing = bodyLineSpacing
    textView.typingAttributes[.paragraphStyle] = style
    textView.textStorage?.addAttribute(
      .paragraphStyle, value: style, range: NSRange(location: 0, length: length))
    guard isOpening, textView.selectedRange() == NSRange(location: 0, length: length) else {
      return
    }
    isOpening = false
    textView.setSelectedRange(NSRange(location: length, length: 0))
  }
}

private struct FileChip: View {
  let file: URL
  /// A folder has none.
  let size: String?
  let words: SearchWords
  @State private var isHovered = false
  @GestureState private var isPressed = false

  var body: some View {
    let name = file.lastPathComponent
    let shape = RoundedRectangle(cornerRadius: Radius.medium)
    Label {
      HStack(spacing: 8) {
        Text(words.marked(in: name))
          // A shortened name could hide the word that was found.
          .lineLimit(words.count(in: name) > 0 ? nil : 1)
          .truncationMode(.middle)
          .help(name)
        if let size { Text(size).foregroundStyle(Color.onSurfaceMuted).fixedSize() }
      }
      .font(.mono)
    } icon: {
      Image(systemName: "doc.text").foregroundStyle(Color.accent)
    }
    .padding(.horizontal, 11)
    .padding(.vertical, 8)
    .background { PointerTint(shape: shape, isHovered: isHovered, isPressed: isPressed) }
    .background(Color.surface, in: shape)
    .overlay { shape.strokeBorder(Color.outline) }
    .contentShape([.interaction, .focusEffect], shape)
    .onHover { isHovered = $0 }
    .focusable()
    .onTapGesture(count: 2, perform: open)
    .simultaneousGesture(
      LongPressGesture(minimumDuration: .infinity).updating($isPressed) { isDown, isPressed, _ in
        isPressed = isDown
      }
    )
    .onKeyPress(keys: [.space, .return]) { _ in
      open()
      return .handled
    }
    .contextMenu {
      Button("Show in Finder") {
        if !NSWorkspace.shared.selectFile(file.path, inFileViewerRootedAtPath: "") {
          NSSound.beep()
        }
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityHint("Opens the file")
    .accessibilityAction(.default, open)
  }

  /// Beeps when the file was moved or deleted in Finder.
  private func open() {
    if !NSWorkspace.shared.open(file) { NSSound.beep() }
  }
}
