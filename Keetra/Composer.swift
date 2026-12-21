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
      HStack(spacing: 8) {
        Button("Screenshot", systemImage: "camera.viewfinder") {
          Task { await model.takeScreenshot() }
        }
        .disabled(model.isTakingScreenshot)
        .help(hotkeys.tooltip("Take a screenshot", for: .screenshot))
        Button("Add files", systemImage: "paperclip") { isChoosingFiles = true }
        Button("Text", systemImage: "text.alignleft") {
          isWritingWhileRecording = isRecording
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
        if model.isCopyingFiles {
          ProgressView().controlSize(.small)
          Text("Copying files…").font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
        }
      }
      .buttonStyle(ControlButtonStyle(kind: .secondary))
      if isRecording {
        if isWritingWhileRecording {
          field
            .onExitCommand { isWritingWhileRecording = false }
        }
        RecordingBar(time: model.recordedTime, levels: model.levels) {
          Task { await model.stop() }
        }
      } else {
        field
      }
    }
    .fileImporter(
      isPresented: $isChoosingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true
    ) { result in
      if case .success(let files) = result { Task { await model.addFiles(files) } }
    }
    .fileDialogConfirmationLabel("Add")
  }

  private var isRecording: Bool {
    if case .recording = model.phase { true } else { false }
  }

  private var isDraftBlank: Bool {
    draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
      .padding(8)
      if isDraftBlank && !isRecording {
        Button {
          Task { await model.record() }
        } label: {
          Image(systemName: "mic").accessibilityLabel("Record a new capture")
        }
        .buttonStyle(ControlButtonStyle(kind: .secondary))
        .help("Record a new capture")
        .disabled(model.phase != .idle)
      } else {
        Button("Add note", action: addNote)
          .buttonStyle(ControlButtonStyle(kind: .primary))
          .disabled(isDraftBlank)
          .padding(.vertical, 2)
      }
    }
    .padding(8)
    .background(Color.surface, in: .rect(cornerRadius: 8))
    .overlay {
      RoundedRectangle(cornerRadius: 8).strokeBorder(
        isFieldFocused ? Color(nsColor: .keyboardFocusIndicatorColor) : Color.outline,
        lineWidth: isFieldFocused ? 3 : 1)
    }
  }

  private func addNote() {
    guard !isDraftBlank, model.addNote(draft) else { return }
    selection = nil
    draft = ""
    isWritingWhileRecording = false
  }
}
