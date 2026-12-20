import SwiftUI

@main
struct KeetraApp: App {
  var body: some Scene {
    Window("Keetra", id: "main") {
      ContentUnavailableView("No captures yet", systemImage: "waveform")
    }
    .defaultSize(width: 1200, height: 800)
  }
}
