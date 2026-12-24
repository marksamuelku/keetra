import SwiftUI

struct CaptureList: View {
  @Bindable var model: CaptureModel

  @Environment(GlobalHotkeys.self) private var hotkeys
  @State private var pointer = RowPointer()

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Image("KeetraMark").foregroundStyle(Color.accent).accessibilityHidden(true)
        Text("Keetra").font(.wordmark).accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        Button(action: model.startNewCapture) {
          Image(systemName: "plus").accessibilityLabel("New capture")
        }
        .buttonStyle(IconButtonStyle())
        .disabled(!model.canStartNewCapture)
        .help("New capture (⌘N)")
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      SearchField(text: Binding(get: { model.search.query }, set: { model.search.find($0) }))
        .padding([.horizontal, .bottom], 16)
      if let trouble = model.search.trouble {
        SearchNotice(trouble: trouble).padding([.horizontal, .bottom], 16)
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
    // The query that chose these rows, or their previews would change before the rows do.
    let words = SearchWords(model.search.matches?.query ?? model.search.query)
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
            isRecording: capture.id == model.recordingCapture?.id, pointer: pointer
          )
          .contextMenu {
            let isSaved = capture.id != model.recordingCapture?.id
            if isSaved {
              Button("Rename…") { model.startRename(of: capture) }
                .disabled(!capture.damagedFiles.isEmpty)
            }
            Button("Show in Finder") {
              if !NSWorkspace.shared.open(capture.folder) { NSSound.beep() }
            }
            if isSaved {
              Button("Move to Trash…") { model.askToMoveToTrash(capture) }
                .disabled(model.waitingForTrash.contains(capture.id))
            }
          }
        }
      }
      if model.hasNoMatches, let query = model.search.matches?.query {
        Text("No captures match “\(query)”")
          .font(.bodySmall)
          .foregroundStyle(Color.onSurfaceMuted)
          .selectionDisabled()
          .listRowSeparator(.hidden)
          .id(Self.noMatches)
      }
    }
    .environment(\.defaultMinListRowHeight, 0)
    .scrollContentBackground(.hidden)
    .background {
      RowPointerReader(pointer: pointer, rows: days.flatMap { [nil] + $0.captures.map(\.id) })
    }
    // The list keeps a small scroll offset when its rows get fewer, and then hides the first ones.
    .onChange(of: model.search.matches?.query) {
      if let day = days.first {
        scroll.scrollTo(day.id, anchor: .top)
      } else {
        scroll.scrollTo(Self.noMatches, anchor: .top)
      }
    }
    // The menu bar can rename a capture whose row is out of view, and the name field is in the row.
    .onChange(of: model.renaming) {
      if let renaming = model.renaming { scroll.scrollTo(renaming) }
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
        if let keys = hotkeys.workingKeys(of: .record) {
          keys.text.foregroundStyle(Color.onSurfaceMuted)
        }
      }
    }
    .buttonStyle(ControlButtonStyle(kind: .secondary))
    .disabled(model.phase != .idle)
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
      .focusedValue(\.isTyping, true)
      .focusedSceneValue(\.searchField, $isFocused)
      .onKeyPress(.escape) {
        if text.isEmpty { return .ignored }
        text = ""
        return .handled
      }
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Label("Clear search", systemImage: "xmark.circle.fill")
            .foregroundStyle(Color.onSurfaceMuted)
        }
        .buttonStyle(IconButtonStyle())
        .help("Clear search")
        // Keeps the symbol where the field's text and edge leave room for it.
        .padding(.horizontal, -6)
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

private struct SearchNotice: View {
  let trouble: CaptureSearch.Trouble

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      switch trouble {
      case .tryingAgain:
        ProgressView().controlSize(.small).accessibilityHidden(true)
        Text("Search is busy. Trying again…")
          .font(.bodySmall)
          .foregroundStyle(Color.onSurfaceMuted)
      case .busy:
        failure(
          "Search is busy",
          advice: "Another copy of Keetra may be using it. Quit that copy, then search again.")
      case .notWorking:
        failure(
          "Search isn't working",
          advice: "Check that your disk has free space, then search again.")
      }
    }
    // The list below gives up its height first. Otherwise a small window cuts this text off.
    .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private func failure(_ title: String, advice: String) -> some View {
    Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.titleText)
      Text(advice).font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
    }
  }
}

private struct CaptureRow: View {
  let model: CaptureModel
  let capture: Capture
  let words: SearchWords
  let isSelected: Bool
  let isRecording: Bool
  let pointer: RowPointer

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
            } else if !capture.damagedFiles.isEmpty {
              Label("Damaged", systemImage: "exclamationmark.triangle").font(.labelText)
            } else if capture.hasRecording {
              Text(capture.duration?.timestamp ?? "Unknown length").font(.mono)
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
          image: screenshot, maxSize: CGSize(width: 44, height: 44), radius: Radius.small)
      }
    }
    .padding(.horizontal, 11)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: isRenaming ? .contain : .combine)
    .contentShape(.rect)
    .pointerStyle(isRenaming ? nil : .link)
    .listRowInsets(EdgeInsets(top: 0, leading: -7, bottom: 0, trailing: -7))
    .listRowSeparator(.hidden)
    .listRowBackground(RowFill(capture: capture.id, isSelected: isSelected, pointer: pointer))
  }
}

/// On its own, because the pointer passes many rows during a scroll.
private struct RowFill: View {
  let capture: Capture.ID
  let isSelected: Bool
  let pointer: RowPointer

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.control)
    let isHovered = !isSelected && pointer.row == capture
    PointerTint(shape: shape, isHovered: isHovered, isPressed: isHovered && pointer.isPressed)
      .background(isSelected ? Color.accentContainer : .clear, in: shape)
      .padding(.horizontal, 9)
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
      .focusedValue(\.isTyping, true)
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
