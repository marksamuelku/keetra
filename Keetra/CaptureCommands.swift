import SwiftUI

/// The open capture and what its header can do with it now. An action is nil while it can't run.
struct OpenCapture {
  let capture: Capture
  let copy: (() -> Void)?
  let export: (() -> Void)?
}

/// What the main window tells the menu bar. All are nil while another window is in front.
extension FocusedValues {
  /// False while something covers the window, because the commands would act behind it.
  @Entry var takesCommands: Bool?
  @Entry var searchField: FocusState<Bool>.Binding?
  @Entry var openCapture: OpenCapture?
  /// Set while a text field has the focus.
  @Entry var isTyping: Bool?
}

/// The capture's actions in the menu bar.
struct CaptureCommands: Commands {
  let model: CaptureModel

  var body: some Commands {
    CommandGroup(replacing: .newItem) { FileCommands(model: model) }
    CommandGroup(after: .pasteboard) { EditCommands() }
  }
}

private struct FileCommands: View {
  let model: CaptureModel
  @FocusedValue(\.takesCommands) private var takesCommands
  @FocusedValue(\.openCapture) private var openCapture
  @FocusedValue(\.isTyping) private var isTyping

  var body: some View {
    let open = takesCommands == true ? openCapture : nil
    let capture = open?.capture
    Button(model.isRecording ? "Stop" : "Record") {
      Task { if model.isRecording { await model.stop() } else { await model.record() } }
    }
    .disabled(!model.isRecording && !model.hudOffersRecording)
    Divider()
    Button("Export Folder…") { open?.export?() }
      .disabled(open?.export == nil)
    Button("Rename…") { if let capture { model.startRename(of: capture) } }
      .disabled(capture.map(model.canRename) != true)
    Button("Move to Trash…") { if let capture { model.askToMoveToTrash(capture) } }
      // Without the keys while a field has the focus: there ⌘⌫ deletes the line.
      .keyboardShortcut(isTyping == true ? nil : KeyboardShortcut(.delete))
      .disabled(capture.map { model.waitingForTrash.contains($0.id) } ?? true)
  }
}

private struct EditCommands: View {
  @FocusedValue(\.takesCommands) private var takesCommands
  @FocusedValue(\.openCapture) private var openCapture
  @FocusedValue(\.searchField) private var searchField

  var body: some View {
    let copy = takesCommands == true ? openCapture?.copy : nil
    Button("Copy as Markdown") { copy?() }
      .keyboardShortcut("c", modifiers: [.command, .shift])
      .disabled(copy == nil)
    Divider()
    Button("Find") { searchField?.wrappedValue = true }
      .keyboardShortcut("f")
      .disabled(takesCommands != true || searchField == nil)
  }
}

extension CaptureModel {
  /// The name field is in the capture's row, which a search can leave out.
  func canRename(_ capture: Capture) -> Bool {
    capture.damagedFiles.isEmpty && listedCaptures.contains { $0.id == capture.id }
  }

  /// Not SwiftUI's alert: while its sheet closes, `MainView` would take it for the quit dialog.
  func askToMoveToTrash(_ capture: Capture) {
    let alert = NSAlert()
    alert.messageText = "Move “\(capture.excerpt.heading)” to the Trash?"
    alert.informativeText = "Its transcript, notes, screenshots and files go with it."
    if transcriptStep(of: capture) != nil {
      alert.informativeText += """
         Its final transcript isn't done and won't be made. Keetra doesn't save audio, so the \
        recording itself is lost.
        """
    }
    alert.addCancelButton()
    alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
    guard alert.runModal() == .alertSecondButtonReturn else { return }
    Task { await moveToTrash(capture.id) }
  }
}
