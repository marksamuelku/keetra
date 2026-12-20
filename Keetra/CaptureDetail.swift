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
            EntryRow(entry: entry, hasJustArrived: isRecording && index == newestTranscript)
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
  @ViewBuilder let content: Content

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 0) {
      Text(time.timestamp)
        .font(.mono.monospacedDigit())
        .foregroundStyle(Color.onSurfaceMuted)
        .frame(width: 64, alignment: .leading)
      content
    }
  }
}

private struct EntryRow: View {
  let entry: Entry
  let hasJustArrived: Bool

  var body: some View {
    TimelineRow(time: entry.time) {
      switch entry.content {
      case .transcript(let text):
        Text(text).font(.bodyText)
          .foregroundStyle(hasJustArrived ? Color.accent : Color.onSurface)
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
      }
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
