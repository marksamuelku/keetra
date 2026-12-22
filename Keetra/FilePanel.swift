import AppKit

extension CaptureModel {
  /// Shows the panel on the main window. Returns what the person chose, and nothing when they cancel.
  /// SwiftUI's `fileImporter` closes its panel when a recording starts or stops, because its view is
  /// replaced, and then never opens or reports one again.
  func choose(in panel: NSOpenPanel) async -> [URL] {
    guard !isFilePanelOpen, let window = NSApp.windows.first(where: \.isMainKeetraWindow) else {
      return []
    }
    isFilePanelOpen = true
    defer { isFilePanelOpen = false }
    return await panel.beginSheetModal(for: window) == .OK ? panel.urls : []
  }
}
