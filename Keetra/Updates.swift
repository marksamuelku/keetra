import Sparkle
import SwiftUI

/// Disabled until the updater is started, which a Debug build never does.
struct CheckForUpdatesButton: View {
  let updater: SPUUpdater
  @State private var canCheckForUpdates = false

  var body: some View {
    Button("Check for Updates…") { updater.checkForUpdates() }
      .disabled(!canCheckForUpdates)
      .onReceive(updater.publisher(for: \.canCheckForUpdates)) { canCheckForUpdates = $0 }
  }
}

struct UpdateSetting: View {
  let updater: SPUUpdater
  // Observed, not stored: the question Sparkle asks on the second launch sets it too.
  @State private var checksAutomatically = false

  var body: some View {
    Toggle(
      isOn: Binding(
        get: { checksAutomatically }, set: { updater.automaticallyChecksForUpdates = $0 })
    ) {
      Text("Check for Updates Automatically").font(.bodyText)
      Text("Once a day, Keetra asks GitHub for a newer version.")
        .font(.bodySmall)
        .foregroundStyle(Color.onSurfaceMuted)
    }
    .toggleStyle(.switch)
    .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) {
      checksAutomatically = $0
    }
  }
}
