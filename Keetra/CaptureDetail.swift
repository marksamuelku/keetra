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
          ForEach(Array(capture.entries.enumerated()), id: \.offset) { index, entry in
            EntryRow(
              entry: entry, folder: capture.folder,
              hasJustArrived: isRecording && index == newestTranscript, raw: rawText(of: entry)
            ) { text in
              model.editTranscript(at: entry.time, to: text, in: capture)
            }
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

  /// Nil while the final pass can still replace the text, and so a correction.
  private func rawText(of entry: Entry) -> String? {
    guard !capture.isTranscriptPending else { return nil }
    return capture.rawTranscript.first { $0.time == entry.time }.flatMap {
      if case .transcript(let text) = $0.content { text } else { nil }
    }
  }

  private var newestTranscript: Int? { capture.entries.lastIndex(where: \.isTranscript) }
  private var isRecording: Bool { model.recordingCapture?.id == capture.id }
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
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(capture.markdown(root: capture.folder), forType: .string)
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
  /// Shown in the gutter, under the time.
  var thumbnail: URL?
  @ViewBuilder let content: Content

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        Text(time.timestamp)
          .font(.mono.monospacedDigit())
          .foregroundStyle(Color.onSurfaceMuted)
        if let thumbnail { Thumbnail(image: thumbnail, width: 56) }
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
  let entry: Entry
  let folder: URL
  let hasJustArrived: Bool
  /// Only for transcript text that can be corrected.
  let raw: String?
  let save: (String) -> Bool

  var body: some View {
    TimelineRow(time: entry.time, thumbnail: thumbnail) {
      switch entry.content {
      case .transcript(let text):
        if let raw {
          TranscriptText(text: text, raw: raw, save: save)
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

  private var thumbnail: URL? {
    guard case .screenshot(let path) = entry.content else { return nil }
    return folder.appending(path: path)
  }
}

private struct TranscriptText: View {
  let text: String
  let raw: String
  /// Returns false when the text couldn't be saved.
  let save: (String) -> Bool
  @State private var draft: String?
  @State private var selection: TextSelection?
  @State private var isHovered = false
  @FocusState private var isFocused: Bool

  var body: some View {
    if let draft {
      TextField(
        "Transcript text",
        text: Binding {
          draft
        } set: {
          self.draft = $0
        },
        selection: $selection, axis: .vertical
      )
      .textFieldStyle(.plain)
      .font(.bodyText)
      .focused($isFocused)
      .onSubmit(finish)
      .onKeyPress(keys: [.return]) { press in
        guard press.modifiers.contains(.command) else { return .ignored }
        finish()
        return .handled
      }
      .onExitCommand { self.draft = nil }
      .onChange(of: isFocused) { if !isFocused { finish() } }
      // Outside the text's frame, so the text doesn't move when editing starts.
      .overlay {
        RoundedRectangle(cornerRadius: 4)
          .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)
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
        if text != raw {
          Button("Restore Raw Text") { _ = save(raw) }
        }
      }
    }
  }

  private func edit() {
    draft = text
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

  /// Blank or unchanged text saves nothing: an empty entry would leave nothing to click.
  private func finish() {
    guard let draft else { return }
    if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft == text || save(draft)
    {
      self.draft = nil
    }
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
