import SwiftUI

struct CaptureDetail: View {
  let model: CaptureModel
  let capture: Capture

  /// The pane is too narrow for the full insets, and for things beside each other.
  let isNarrow: Bool

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          header
            .padding(.horizontal, isNarrow ? 16 : 34)
            .padding(.top, 12)
            .padding(.bottom, 24)
          Rectangle().fill(Color.outline).frame(height: 1)
          timeline
            .padding(.horizontal, isNarrow ? 16 : 52)
            .padding(.vertical, 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id("timeline")
      }
      // Keeps the newest text in view, unless the person has scrolled up to read.
      .defaultScrollAnchor(isRecording ? .bottom : nil, for: .initialOffset)
      .defaultScrollAnchor(isRecording ? .bottom : nil, for: .sizeChanges)
      .onChange(of: capture.entries.count { !$0.isTranscript }) {
        // Not to the last entry: that stops above the bottom padding, and live text then no longer
        // stays in view.
        proxy.scrollTo("timeline", anchor: .bottom)
      }
    }
  }

  private var header: some View {
    let layout =
      isNarrow
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
      : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
    return layout {
      VStack(alignment: .leading, spacing: 4) {
        // A text without punctuation is one sentence, however long it is.
        Text(isRecording ? "Recording" : capture.excerpt.heading)
          .font(.headlineLarge)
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
      if !isRecording { CaptureActions(model: model, capture: capture) }
    }
  }

  private var timeline: some View {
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
          model: model, capture: capture, entry: item.entry, screenshots: screenshots,
          screenshotIndex: item.screenshotIndex,
          hasJustArrived: isRecording && item.index == newestTranscript)
      }
    }
  }

  private var hint: String? {
    if isRecording { return capture.entries.isEmpty ? "Click Stop when you're done." : nil }
    return capture.damagedFiles.contains(.entries)
      || capture.entries.contains(where: \.isTranscript)
      ? nil : "This capture has no transcript."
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

private struct CaptureActions: View {
  private enum Action { case copied, exported }

  let model: CaptureModel
  let capture: Capture
  @State private var isChoosingFolder = false
  @State private var finished: Action?

  var body: some View {
    HStack(spacing: 8) {
      Button {
        isChoosingFolder = true
      } label: {
        Label(finished == .exported ? "Exported" : "Export folder", systemImage: "folder")
          .foregroundStyle(Color.onSurfaceMuted)
      }
      .buttonStyle(ControlButtonStyle(kind: .toolbar))
      .disabled(model.isCopyingFiles)
      Button(finished == .copied ? "Copied" : "Copy as Markdown", systemImage: "doc.on.doc") {
        guard let markdown = model.markdown(of: capture) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        show(.copied, announcement: "Copied")
      }
      .buttonStyle(ControlButtonStyle(kind: .primary))
      .disabled(capture.entries.isEmpty)
    }
    .fixedSize()
    .task(id: finished) {
      guard finished != nil, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      finished = nil
    }
    .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
      guard case .success(let directory) = result else { return }
      Task {
        if await model.export(capture, to: directory) {
          show(.exported, announcement: "Exported")
        }
      }
    }
    .fileDialogMessage("Choose where to save a copy of this capture's folder.")
    .fileDialogConfirmationLabel("Export")
  }

  private func show(_ action: Action, announcement: String) {
    finished = action
    AccessibilityNotification.Announcement(announcement).post()
  }
}

private struct TimelineRow<Content: View>: View {
  let time: TimeInterval
  /// Shown in the gutter, under the time.
  let thumbnail: ScreenshotThumbnail?
  @ViewBuilder let content: Content

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        Text(time.timestamp)
          .font(.mono.monospacedDigit())
          .foregroundStyle(Color.onSurfaceMuted)
        thumbnail
      }
      .frame(width: 64, alignment: .leading)
      content
    }
  }
}

struct Thumbnail: View {
  let image: URL
  let width: CGFloat

  var body: some View {
    AsyncImage(url: image) { image in
      image.resizable().scaledToFit()
    } placeholder: {
      Color.surface.aspectRatio(4 / 3, contentMode: .fit)
    }
    .frame(width: width)
    .clipShape(.rect(cornerRadius: Radius.small))
    .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color.outline) }
    .accessibilityHidden(true)
  }
}

private struct EntryRow: View {
  let model: CaptureModel
  let capture: Capture
  let entry: Entry
  let screenshots: [URL]
  let screenshotIndex: Int?
  let hasJustArrived: Bool

  var body: some View {
    TimelineRow(time: entry.time, thumbnail: thumbnail) {
      switch entry.content {
      case .transcript(let text):
        if model.rawText(at: entry.time, in: capture) != nil {
          TranscriptText(model: model, capture: capture, time: entry.time, text: text)
        } else {
          Text(text).font(.bodyText)
            .foregroundStyle(hasJustArrived ? Color.accent : Color.onSurface)
        }
      case .note(let text):
        VStack(alignment: .leading, spacing: 4) {
          Text("Typed note").font(.labelText).foregroundStyle(Color.onSurfaceMuted)
          Text(text).font(.bodyText)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: .rect(cornerRadius: Radius.medium))
        .overlay { RoundedRectangle(cornerRadius: Radius.medium).strokeBorder(Color.outline) }
      case .file(let path, let size):
        FileChip(
          symbol: "doc", name: URL(filePath: path).lastPathComponent,
          detail: size?.formatted(.byteCount(style: .file)))
      case .screenshot(let path):
        HStack(spacing: 8) {
          Text("Screenshot").font(.labelText).foregroundStyle(Color.onSurfaceMuted)
          Text(URL(filePath: path).lastPathComponent).font(.mono).lineLimit(1)
            .truncationMode(.middle)
        }
      case .star:
        Label("Starred", systemImage: "star.fill").font(.titleText).foregroundStyle(Color.accent)
      }
    }
  }

  private var thumbnail: ScreenshotThumbnail? {
    screenshotIndex.map {
      ScreenshotThumbnail(capture: capture.id, screenshots: screenshots, index: $0)
    }
  }
}

private struct TranscriptText: View {
  let model: CaptureModel
  let capture: Capture
  let time: TimeInterval
  let text: String
  @State private var editor = LineEditor()
  @State private var isHovered = false
  @FocusState private var isFocused: Bool

  var body: some View {
    if isEditing {
      TextField("Transcript text", text: draft, axis: .vertical)
        .textFieldStyle(.plain)
        .accessibilityLabel("Transcript text")
        .font(.bodyText)
        .focused($isFocused)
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
            textView.string == model.transcriptDraft
          else { return }
          editor.selectionChanged(in: textView)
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
        Text(text).font(.bodyText).foregroundStyle(Color.onSurface)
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
        if text != model.rawText(at: time, in: capture) {
          Button("Restore Raw Text") { model.restoreRawText(at: time, in: capture) }
        }
      }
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
    editor.isOpening = true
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

/// Puts the caret at the end when a line opens. AppKit selects all of a field's text when it takes
/// the focus, and the next key would replace it. This acts inside AppKit's own change, because a key
/// can arrive before the next SwiftUI update.
@MainActor
private final class LineEditor {
  /// Until AppKit's select-all, so the person's own ⌘A still works.
  var isOpening = false
  private(set) weak var textView: NSTextView?

  func selectionChanged(in textView: NSTextView) {
    self.textView = textView
    let length = textView.string.utf16.count
    guard isOpening, textView.selectedRange() == NSRange(location: 0, length: length) else {
      return
    }
    isOpening = false
    textView.setSelectedRange(NSRange(location: length, length: 0))
  }
}

private struct FileChip: View {
  let symbol: String
  let name: String
  let detail: String?

  var body: some View {
    Label {
      HStack(spacing: 8) {
        Text(name).lineLimit(1).truncationMode(.middle).help(name)
        if let detail { Text(detail).foregroundStyle(Color.onSurfaceMuted).fixedSize() }
      }
      .font(.mono)
    } icon: {
      Image(systemName: symbol)
    }
    .padding(8)
    .background(Color.surface, in: .rect(cornerRadius: Radius.medium))
    .overlay { RoundedRectangle(cornerRadius: Radius.medium).strokeBorder(Color.outline) }
  }
}
