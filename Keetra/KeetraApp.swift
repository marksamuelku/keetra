import SwiftUI

@main
struct KeetraApp: App {
  @State private var model = CaptureModel(
    store: CaptureStore(root: .applicationSupportDirectory.appending(path: "Keetra/Captures")),
    speech: SpeechModel(
      recognizer: Parakeet(
        modelsFolder: .applicationSupportDirectory.appending(path: "Keetra/Models")),
      idleTime: .seconds(300)))

  init() {
    Font.registerFraunces()
  }

  var body: some Scene {
    Window("Keetra", id: "main") {
      MainView(model: model)
        .task { await model.load() }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1200, height: 800)
  }
}
