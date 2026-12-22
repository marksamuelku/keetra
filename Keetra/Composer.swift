import SwiftUI

struct Composer: View {
  let model: CaptureModel
  /// Held by the parent, so text that isn't added yet survives the switch from recording to saved.
  @Binding var draft: String
  @Environment(GlobalHotkeys.self) private var hotkeys
  @State private var isChoosingFiles = false
  @State private var isWritingWhileRecording = false
  @State private var selection: TextSelection?
  @FocusState private var isFieldFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if model.isCopyingFiles {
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
        HStack(spacing: 8) {
          actions
          Spacer(minLength: 0)
          if isDraftBlank { microphoneButton } else { addButton }
        }
        // Add note is higher than the microphone, and the first typed letter puts it there.
        .frame(height: 34)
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
    .fileImporter(
      isPresented: $isChoosingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true
    ) { result in
      if case .success(let files) = result { Task { await model.addFiles(files) } }
    }
    .fileDialogConfirmationLabel("Add")
    .preference(key: FilePanelIsOpen.self, value: isChoosingFiles)
  }

  private var showsField: Bool { !model.isRecording || isWritingWhileRecording }

  private var isDraftBlank: Bool {
    draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var actions: some View {
    HStack(spacing: 4) {
      if model.isRecording {
        Button("Star", systemImage: "star") { model.star() }
          .help(hotkeys.tooltip("Star this moment", for: .star))
      }
      Button("Screenshot", systemImage: "camera.viewfinder") {
        Task { await model.takeScreenshot() }
      }
      .disabled(model.isTakingScreenshot)
      .help(hotkeys.tooltip("Take a screenshot", for: .screenshot))
      Button("Add files", systemImage: "paperclip") { isChoosingFiles = true }
      if model.isRecording { Button("Text", systemImage: "text.alignleft", action: write) }
    }
    .buttonStyle(ControlButtonStyle(kind: .toolbar))
    .fixedSize()
  }

  private var microphoneButton: some View {
    Button {
      Task { await model.record() }
    } label: {
      Image(systemName: "mic")
        .accessibilityLabel("Record a new capture")
        .frame(width: 30, height: 30)
    }
    .buttonStyle(ControlButtonStyle(kind: .microphone))
    .help("Record a new capture")
    .disabled(model.phase != .idle)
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
        prompt: Text("Type or paste a note").foregroundStyle(Color.onSurfaceMuted), axis: .vertical
      )
      .textFieldStyle(.plain)
      .accessibilityLabel("Note")
      .font(.bodyText)
      .lineLimit(1...8)
      .focused($isFieldFocused)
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
    draft = ""
    isWritingWhileRecording = false
  }
}
