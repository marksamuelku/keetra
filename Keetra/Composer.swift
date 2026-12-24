import SwiftUI

struct Composer: View {
  let model: CaptureModel
  /// Of the capture that the note goes to.
  @Binding var draft: String
  @Environment(GlobalHotkeys.self) private var hotkeys
  @State private var isWritingWhileRecording = false
  @State private var selection: TextSelection?
  @FocusState private var isFieldFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if addsToHiddenRecording {
        HStack(spacing: 8) {
          Text("Adding to the live recording").font(.bodySmall)
          Spacer(minLength: 0)
          Button("Return to recording") { model.selection = nil }
            .buttonStyle(ControlButtonStyle(kind: .toolbar))
        }
        .padding(.leading, 8)
      }
      if let target = model.additionTarget, model.isAddingFiles(to: target.id) {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text("Copying files…").font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
        }
        .padding(.horizontal, 8)
      }
      if showsField { field }
      if model.isRecording {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 16) {
            RecordingControls(model: model)
            Spacer(minLength: 0)
            actions
          }
          VStack(alignment: .leading, spacing: 8) {
            RecordingControls(model: model)
            // In line with Stop, not with its label.
            actions.padding(.leading, -8)
          }
        }
        .padding(.leading, 8)
      } else {
        // Beside the buttons where it fits, so the panel doesn't grow at the first key.
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 8) {
            actions
            Spacer(minLength: 0)
            draftCue
            addButton
          }
          VStack(alignment: .leading, spacing: 8) {
            draftCue.padding(.horizontal, 8)
            HStack(spacing: 8) {
              actions
              Spacer(minLength: 0)
              addButton
            }
          }
        }
      }
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 10)
    .background(Color.surface, in: .rect(cornerRadius: Radius.large))
    .overlay {
      // The focus state can stay true after the field is gone, when the window got narrower before.
      let hasFocus = showsField && isFieldFocused
      RoundedRectangle(cornerRadius: Radius.large).strokeBorder(
        hasFocus ? Color(nsColor: .keyboardFocusIndicatorColor) : Color.outline,
        lineWidth: hasFocus ? 3 : 1)
    }
    // Or an unsent note stays out of sight after the window was closed during its recording.
    .onAppear { isWritingWhileRecording = !isDraftBlank }
    .onChange(of: model.isNoteFieldWanted, initial: true) {
      guard model.isNoteFieldWanted else { return }
      model.isNoteFieldWanted = false
      // In the next update, as in `write`.
      DispatchQueue.main.async { isFieldFocused = true }
    }
  }

  private var showsField: Bool { !model.isRecording || isWritingWhileRecording }

  private var isDraftBlank: Bool { draft.isBlank }

  private var addsToHiddenRecording: Bool { model.addsToHiddenRecording }

  /// For VoiceOver, which can reach a control without the line that says where it adds.
  private func spoken(_ title: String) -> String {
    addsToHiddenRecording ? "\(title) for the live recording" : title
  }

  @ViewBuilder private var draftCue: some View {
    if model.showsDraftCue {
      Text("Draft · Add note to include it in Markdown")
        .font(.bodySmall)
        .foregroundStyle(Color.onSurfaceMuted)
    }
  }

  private var actions: some View {
    HStack(spacing: 4) {
      if model.isRecording {
        Button("Star", systemImage: "star") { model.star() }
          .accessibilityLabel(spoken("Star"))
          .help(hotkeys.tooltip("Star this moment", for: .star))
      }
      Button("Screenshot", systemImage: "camera.viewfinder") {
        Task { await model.takeScreenshot() }
      }
      .accessibilityLabel(spoken("Screenshot"))
      .disabled(model.isTakingScreenshot)
      .help(hotkeys.tooltip("Take a screenshot", for: .screenshot))
      Button("Add files", systemImage: "paperclip") {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        Task {
          let files = await model.choose(in: panel)
          if !files.isEmpty { await model.addFiles(files) }
        }
      }
      .accessibilityLabel(spoken("Add files"))
      if model.isRecording { Button("Text", systemImage: "text.alignleft", action: write) }
    }
    .buttonStyle(ControlButtonStyle(kind: .toolbar))
    .fixedSize()
  }

  private var addButton: some View {
    Button("Add note", action: addNote)
      .buttonStyle(ControlButtonStyle(kind: .primary))
      .disabled(isDraftBlank)
  }

  private var field: some View {
    HStack(alignment: .bottom, spacing: 8) {
      TextField(
        "Note", text: $draft, selection: $selection,
        prompt: Text(addsToHiddenRecording ? "Note for the live recording" : "Type or paste a note")
          .foregroundStyle(Color.onSurfaceMuted),
        axis: .vertical
      )
      .textFieldStyle(.plain)
      .accessibilityLabel(spoken("Note"))
      .font(.bodyText)
      .lineLimit(1...8)
      .focused($isFieldFocused)
      .focusedValue(\.isTyping, true)
      .onSubmit(addNote)
      .onExitCommand(perform: model.isRecording ? { isWritingWhileRecording = false } : nil)
      // In recording, as high as Add note beside it.
      .padding(.vertical, model.isRecording ? 7 : 4)
      if model.isRecording { addButton }
    }
    .padding(.horizontal, 8)
  }

  private func write() {
    isWritingWhileRecording = true
    // In the next update: asked for while the field is being added, SwiftUI gives the focus to
    // the capture list.
    DispatchQueue.main.async {
      isFieldFocused = true
      // One update later still, because taking the focus selects the whole draft, and the next
      // key would replace it.
      DispatchQueue.main.async {
        selection = TextSelection(insertionPoint: draft.endIndex)
      }
    }
  }

  private func addNote() {
    guard !isDraftBlank, model.addNote(draft) else { return }
    selection = nil
    isWritingWhileRecording = false
  }
}

extension CaptureModel {
  /// Whether the composer adds to the recording while another capture is open above it.
  var addsToHiddenRecording: Bool { isRecording && selectedCapture != nil }

  /// Whether the open capture has a note that its Markdown misses until the person adds it. Never for the
  /// recording's own note, which is the one in the composer during a recording.
  var showsDraftCue: Bool {
    guard !isRecording, let target = additionTarget else { return false }
    return !drafts[target.id, default: ""].isBlank
  }
}
