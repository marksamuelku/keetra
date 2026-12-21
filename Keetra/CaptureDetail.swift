import SwiftUI

struct CaptureDetail: View {
  let model: CaptureModel
  let capture: Capture

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          if isRecording {
            heading
          } else {
            let actions = CaptureActions(model: model, capture: capture)
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .top, spacing: 16) {
                heading
                Spacer(minLength: 0)
                actions
              }
              VStack(alignment: .leading, spacing: 16) {
                heading
                actions
              }
            }
          }
          if let step = model.transcriptStep(of: capture) {
            PendingBanner(step: step, modelStatus: model.speech.status) {
              Task { await model.retryTranscripts() }
            }
          }
          if !isRecording {
            if capture.audio == .missing {
              Text("This capture has no audio.")
                .font(.bodyText)
                .foregroundStyle(Color.onSurfaceMuted)
            } else {
              AudioEntry(capture: capture)
            }
          }
          let screenshots = capture.entries.compactMap { entry in
            if case .screenshot(let path) = entry.content {
              capture.folder.appending(path: path)
            } else {
              nil
            }
          }
          ForEach(TimelineItem.items(of: capture.entries)) { item in
            EntryRow(
              model: model, capture: capture, entry: item.entry, screenshots: screenshots,
              hasJustArrived: isRecording && item.index == newestTranscript)
          }
        }
        .padding(24)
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

  private var heading: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(isRecording ? "Recording" : "Untitled capture")
        .font(.headlineLarge).accessibilityAddTraits(.isHeader)
      Text(capture.startedAt, format: .dateTime.weekday(.wide).month().day().hour().minute())
        .font(.bodySmall)
        .foregroundStyle(Color.onSurfaceMuted)
    }
  }

  private var newestTranscript: Int? { capture.entries.lastIndex(where: \.isTranscript) }
  private var isRecording: Bool { model.recordingCapture?.id == capture.id }
}

struct TimelineItem: Identifiable {
  enum ID: Hashable {
    case position(Int)
    case screenshot(path: String)
  }

  let index: Int
  let entry: Entry

  /// A screenshot's row stays the same one when text arrives above it: the open viewer gives the
  /// focus back to its thumbnail.
  var id: ID {
    if case .screenshot(let path) = entry.content {
      .screenshot(path: path)
    } else {
      .position(index)
    }
  }

  static func items(of entries: [Entry]) -> [TimelineItem] {
    entries.enumerated().map { TimelineItem(index: $0, entry: $1) }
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
      Button(finished == .exported ? "Exported" : "Export folder") { isChoosingFolder = true }
        .buttonStyle(CapsuleButtonStyle(kind: .record))
        .disabled(model.isCopyingFiles)
      Button(finished == .copied ? "Copied" : "Copy as Markdown") {
        guard let markdown = model.markdown(of: capture) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        show(.copied, announcement: "Copied")
      }
      .buttonStyle(CapsuleButtonStyle(kind: .primary))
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
  /// Shown in the gutter, under the time: the capture's screenshots, and which one this row has.
  var thumbnail: (screenshots: [URL], index: Int)?
  @ViewBuilder let content: Content

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        Text(time.timestamp)
          .font(.mono.monospacedDigit())
          .foregroundStyle(Color.onSurfaceMuted)
        if let thumbnail {
          ScreenshotThumbnail(screenshots: thumbnail.screenshots, index: thumbnail.index)
        }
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
    .clipShape(.rect(cornerRadius: 4))
    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.outline) }
    .accessibilityHidden(true)
  }
}

private struct EntryRow: View {
  let model: CaptureModel
  let capture: Capture
  let entry: Entry
  let screenshots: [URL]
  let hasJustArrived: Bool

  var body: some View {
    TimelineRow(time: entry.time, thumbnail: thumbnail) {
      switch entry.content {
      case .transcript(let text):
        if capture.rawText(at: entry.time) != nil {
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
        .background(Color.surface, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.outline) }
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

  private var thumbnail: (screenshots: [URL], index: Int)? {
    guard case .screenshot(let path) = entry.content,
      let index = screenshots.firstIndex(of: capture.folder.appending(path: path))
    else { return nil }
    return (screenshots, index)
  }
}

private struct TranscriptText: View {
  let model: CaptureModel
  let capture: Capture
  let time: TimeInterval
  let text: String
  @State private var selection: TextSelection?
  @State private var isHovered = false
  @FocusState private var isFocused: Bool

  var body: some View {
    if isEditing {
      TextField("Transcript text", text: draft, selection: $selection, axis: .vertical)
        .textFieldStyle(.plain)
        .accessibilityLabel("Transcript text")
        .font(.bodyText)
        .focused($isFocused)
        .onSubmit(finish)
        .onKeyPress(keys: [.return]) { press in
          guard press.modifiers.contains(.command) else { return .ignored }
          finish()
          return .handled
        }
        .onExitCommand { model.cancelTranscriptEdit() }
        .onChange(of: isFocused) { if !isFocused { finish() } }
        // Outside the text's frame, so the text doesn't move when editing starts.
        .overlay {
          RoundedRectangle(cornerRadius: 4)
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
            if isHovered { Color.surface.clipShape(.rect(cornerRadius: 4)).padding(-4) }
          }
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .onHover { isHovered = $0 }
      .accessibilityHint("Edits the text")
      .contextMenu {
        if text != capture.rawText(at: time) {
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
      model.transcriptEdit?.text ?? ""
    } set: {
      // A field can still write as it goes away, when another line is already being edited.
      if isEditing { model.transcriptEdit?.text = $0 }
    }
  }

  private func edit() {
    model.startTranscriptEdit(at: time, text: text, in: capture)
    // In the next update: asked for while the field is being added, SwiftUI drops the focus.
    DispatchQueue.main.async {
      isFocused = true
      // One update later still, because taking the focus selects all of the text, and the next key
      // would replace it.
      DispatchQueue.main.async {
        selection = TextSelection(insertionPoint: text.endIndex)
      }
    }
  }

  private func finish() {
    if isEditing { model.finishTranscriptEdit() }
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
    .background(Color.surface, in: .rect(cornerRadius: 8))
    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.outline) }
  }
}

private struct AudioEntry: View {
  let capture: Capture

  var body: some View {
    TimelineRow(time: 0) {
      VStack(alignment: .leading, spacing: 8) {
        FileChip(
          symbol: "waveform",
          name: (capture.audio == .unfinished ? capture.workingAudio : capture.savedAudio)
            .lastPathComponent,
          detail: capture.audio.summary)
        if !capture.isTranscriptPending, !capture.entries.contains(where: \.isTranscript) {
          Text("This capture has no transcript.")
            .font(.bodyText)
            .foregroundStyle(Color.onSurfaceMuted)
        }
      }
    }
  }
}
