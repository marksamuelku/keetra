import SwiftUI

struct CaptureList: View {
  @Bindable var model: CaptureModel

  @Environment(GlobalHotkeys.self) private var hotkeys

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Image("KeetraMark").foregroundStyle(Color.accent).accessibilityHidden(true)
        Text("Keetra").font(.wordmark).accessibilityAddTraits(.isHeader)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      SearchField(text: Binding(get: { model.query }, set: { model.search($0) }))
        .padding([.horizontal, .bottom], 16)
      if case .failure = model.matches {
        SearchFailure().padding([.horizontal, .bottom], 16)
      }
      ScrollViewReader { list(scroll: $0) }
      if !model.isRecording || !model.speech.status.isUsable {
        Rectangle().fill(Color.outline).frame(height: 1)
        VStack(alignment: .leading, spacing: 16) {
          SpeechModelStatus(status: model.speech.status) {
            Task { await model.retryTranscripts() }
          }
          if !model.isRecording { recordButton }
        }
        .padding(18)
      }
    }
  }

  private func list(scroll: ScrollViewProxy) -> some View {
    // With the recording, whatever the search finds.
    let days = CaptureDay.grouping(
      model.listedCaptures + (model.recordingCapture.map { [$0] } ?? []))
    let words = SearchWords(model.query)
    return List(selection: $model.selectedRow) {
      ForEach(days) { day in
        // Not a section's header: that one floats, with a line under it.
        Text(Self.dayFormatter.string(from: day.start))
          .font(.labelText)
          .foregroundStyle(Color.onSurfaceMuted)
          .accessibilityAddTraits(.isHeader)
          .padding(.top, day.id == days.first?.id ? 4 : 20)
          .padding(.bottom, 8)
          .listRowInsets(EdgeInsets(top: 0, leading: 5, bottom: 0, trailing: 5))
          .listRowSeparator(.hidden)
          .selectionDisabled()
          .id(day.id)
        ForEach(day.captures) { capture in
          CaptureRow(
            model: model, capture: capture, words: words,
            isSelected: capture.id == model.selectedRow,
            isRecording: capture.id == model.recordingCapture?.id
          )
          .contextMenu {
            if capture.id != model.recordingCapture?.id {
              Button("Rename…") { model.startRename(of: capture) }
                .disabled(!capture.damagedFiles.isEmpty)
              Button("Move to Trash…") { askToMoveToTrash(capture) }
            }
          }
        }
      }
      if model.hasNoMatches {
        Text("No captures match “\(model.query)”")
          .font(.bodySmall)
          .foregroundStyle(Color.onSurfaceMuted)
          .selectionDisabled()
          .listRowSeparator(.hidden)
          .id(Self.noMatches)
      }
    }
    .environment(\.defaultMinListRowHeight, 0)
    .scrollContentBackground(.hidden)
    // The list keeps a small scroll offset when its rows get fewer, and then hides the first ones.
    .onChange(of: model.query) {
      if let day = days.first {
        scroll.scrollTo(day.id, anchor: .top)
      } else {
        scroll.scrollTo(Self.noMatches, anchor: .top)
      }
    }
  }

  private var recordButton: some View {
    Button {
      Task { await model.record() }
    } label: {
      HStack(spacing: 10) {
        Circle().fill(Color.recording).frame(width: 10, height: 10)
        Text("Record").font(.titleText)
        Spacer(minLength: 0)
        if let keys = hotkeys.keys[.record] {
          keys.text.foregroundStyle(Color.onSurfaceMuted)
        }
      }
    }
    .buttonStyle(ControlButtonStyle(kind: .secondary))
    .disabled(model.phase != .idle)
  }

  /// Not SwiftUI's alert: while its sheet closes, `MainView` would take it for the quit dialog.
  private func askToMoveToTrash(_ capture: Capture) {
    let alert = NSAlert()
    alert.messageText = "Move “\(capture.excerpt.heading)” to the Trash?"
    alert.informativeText = "Its transcript, notes, screenshots and files go with it."
    if model.transcriptStep(of: capture) != nil {
      alert.informativeText += """
         Its final transcript isn't done and won't be made. Keetra doesn't save audio, so the \
        recording itself is lost.
        """
    }
    alert.addCancelButton()
    alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
    guard alert.runModal() == .alertSecondButtonReturn else { return }
    Task { await model.moveToTrash(capture.id) }
  }

  private static let noMatches = "no matches"

  private static let dayFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.doesRelativeDateFormatting = true
    return formatter
  }()
}

/// Escape clears it, like the system's search fields.
private struct SearchField: View {
  @Binding var text: String
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(Color.onSurfaceMuted)
        .accessibilityHidden(true)
      TextField(
        "Search captures", text: $text,
        prompt: Text("Search captures").foregroundStyle(Color.onSurfaceMuted)
      )
      .textFieldStyle(.plain)
      .accessibilityLabel("Search captures")
      .font(.bodySmall)
      .focused($isFocused)
      .onKeyPress(.escape) {
        if text.isEmpty { return .ignored }
        text = ""
        return .handled
      }
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill").accessibilityLabel("Clear search")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Color.onSurfaceMuted)
        .help("Clear search")
      }
    }
    .padding(.horizontal, 10)
    .frame(height: 34)
    .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.medium))
    .overlay {
      RoundedRectangle(cornerRadius: Radius.medium).strokeBorder(
        isFocused ? Color(nsColor: .keyboardFocusIndicatorColor) : Color.outline,
        lineWidth: isFocused ? 3 : 1)
    }
  }
}

private struct SearchFailure: View {
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text("Search isn't working").font(.titleText)
        Text("Check that your disk has free space, then search again.")
          .font(.bodySmall)
          .foregroundStyle(Color.onSurfaceMuted)
      }
    }
    // The list below gives up its height first. Otherwise a small window cuts this text off.
    .fixedSize(horizontal: false, vertical: true)
  }
}
  let words: SearchWords

private struct CaptureRow: View {
  @State private var isScreenshotUnreadable = false
  let model: CaptureModel
  let capture: Capture
  let isSelected: Bool
  let isRecording: Bool

  var body: some View {
    let excerpt = capture.excerpt
    let isRenaming = model.renaming == capture.id
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 4) {
        Group {
          if isRenaming {
            NameField(model: model)
          } else {
            Text(isRecording ? "Recording" : excerpt.heading)
          }
        }
        .font(.titleText)
        .foregroundStyle(isSelected ? Color.onAccentContainer : Color.onSurface)
        if let preview = capture.preview(for: words) ?? excerpt.preview {
          Text(preview).font(.bodySmall)
        }
        if model.waitingForTrash.contains(capture.id) {
          HStack(spacing: 8) {
            ProgressView().controlSize(.mini)
            Text("Goes to Trash after the copy").font(.labelText)
          }
        } else {
          HStack(spacing: 8) {
            Text(capture.startedAt, format: .dateTime.hour().minute())
              .font(.labelText.monospacedDigit())
            if isRecording {
              RecordedTime(model: model)
            } else if capture.damagedFiles.isEmpty {
              Text(capture.duration?.timestamp ?? "Unknown length").font(.mono)
            } else {
              Label("Damaged", systemImage: "exclamationmark.triangle").font(.labelText)
            }
            if capture.isStarred {
              Image(systemName: "star.fill")
                .font(.labelText)
                .foregroundStyle(Color.accent)
                .accessibilityLabel("Starred")
            }
          }
        }
      }
      .lineLimit(1)
      .foregroundStyle(Color.onSurfaceMuted)
      Spacer(minLength: 0)
      if let screenshot = capture.screenshots.first {
        Thumbnail(
          image: screenshot, maxSize: CGSize(width: 44, height: 44), radius: Radius.small,
          isUnreadable: $isScreenshotUnreadable)
      }
    }
    .padding(.horizontal, 11)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: isRenaming ? .contain : .combine)
    .listRowInsets(EdgeInsets(top: 0, leading: -7, bottom: 0, trailing: -7))
    .listRowSeparator(.hidden)
    .listRowBackground(
      RoundedRectangle(cornerRadius: Radius.control)
        .fill(isSelected ? Color.accentContainer : .clear)
        .padding(.horizontal, 9))
  }
}

/// Takes the heading's place, so the row keeps its height.
private struct NameField: View {
  @Bindable var model: CaptureModel
  @FocusState private var isFocused: Bool

  var body: some View {
    TextField("Name", text: $model.nameDraft)
      .textFieldStyle(.plain)
      .accessibilityLabel("Name")
      .focused($isFocused)
      .onSubmit(model.finishRename)
      .onExitCommand(perform: model.cancelRename)
      .onChange(of: isFocused) { if !isFocused { model.finishRename() } }
      .padding(.horizontal, 4)
      .padding(.vertical, 3)
      .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.small))
      .overlay {
        RoundedRectangle(cornerRadius: Radius.small)
          .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2)
      }
      .padding(.horizontal, -4)
      .padding(.vertical, -3)
      .foregroundStyle(Color.onSurface)
      .onAppear {
        // In the next update: asked for while the field is being added, SwiftUI drops the focus.
        DispatchQueue.main.async { isFocused = true }
      }
  }
}

/// On its own, because the time changes many times a second.
private struct RecordedTime: View {
  let model: CaptureModel

  var body: some View {
    HStack(spacing: 8) {
      Circle().fill(Color.recording).frame(width: 7, height: 7)
      Text(model.recordedTime.timestamp).font(.mono)
    }
  }
}
