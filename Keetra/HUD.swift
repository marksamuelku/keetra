import AppKit
import SwiftUI

/// The HUD's window. A non-activating panel that can't become key, so its buttons work without
/// taking the focus from the app in front. It shows on every Space, full-screen apps included.
final class HUDPanel: NSPanel {
  init(model: CaptureModel, hotkeys: GlobalHotkeys) {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isFloatingPanel = true
    level = .statusBar
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    // A panel hides when its app is inactive, and Keetra is inactive while the person works.
    hidesOnDeactivate = false
    canHide = false
    isOpaque = false
    backgroundColor = .clear
    // The capsule draws its own, which follows its shape.
    hasShadow = false
    contentView = NSHostingView(
      rootView: HUD(model: model) { [weak self] size in
        self?.setContentSize(size)
        self?.moveToActiveDisplay()
      }
      .environment(hotkeys))
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.moveToActiveDisplay() }
    }
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.moveToActiveDisplay() }
    }
  }

  /// To the bottom centre of the display that holds the pointer, above the Dock.
  func moveToActiveDisplay() {
    let pointer = NSEvent.mouseLocation
    guard
      let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
        ?? NSScreen.main
    else { return }
    let area = screen.visibleFrame
    setFrameOrigin(CGPoint(x: (area.midX - frame.width / 2).rounded(), y: area.minY))
  }
}

private struct HUD: View {
  let model: CaptureModel
  let resize: (CGSize) -> Void
  @Environment(GlobalHotkeys.self) private var hotkeys

  var body: some View {
    VStack(spacing: 8) {
      if let problem = model.problem { ProblemLine(problem: problem, model: model) }
      bar
    }
    // Room for the shadow, inside the window.
    .padding(24)
    .fixedSize()
    .onGeometryChange(for: CGSize.self, of: \.size, action: resize)
    .foregroundStyle(Color.onSurface)
    .tint(Color.accent)
    // Or the bar would be in the person's screenshot.
    .opacity(model.isTakingScreenshot ? 0 : 1)
  }

  private var bar: some View {
    Group {
      if model.isRecording {
        RecordingHUD(model: model)
      } else {
        HStack(spacing: 8) {
          Image("KeetraMark")
            .resizable()
            .frame(width: 18, height: 18)
            .padding(.horizontal, 8)
            .foregroundStyle(Color.accent)
            .accessibilityLabel("Keetra")
          Button {
            Task { await model.record() }
          } label: {
            Label {
              HStack(spacing: 8) {
                Text("Record").font(.titleText)
                if let keys = hotkeys.keys[.record] {
                  keys.text.foregroundStyle(Color.onSurfaceMuted)
                }
              }
            } icon: {
              Circle().fill(Color.recording).frame(width: 10, height: 10)
            }
          }
          .buttonStyle(ControlButtonStyle(kind: .inset))
          .disabled(model.phase != .idle)
          ScreenshotButton(model: model)
        }
      }
    }
    .imageScale(.large)
    .padding(8)
    .background {
      Capsule().fill(Color.surfaceCard).shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
    .overlay { Capsule().strokeBorder(Color.outline) }
  }
}

/// The main window's notice can be behind the app the person works in, so the HUD names it too.
private struct ProblemLine: View {
  let problem: CaptureModel.Problem
  let model: CaptureModel

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
      Text(problem.title).font(.titleText).lineLimit(1)
      Button("Show") {
        NSApp.activate()
        let window = NSApp.windows.first(where: \.isMainKeetraWindow)
        // Or Settings keeps the keyboard, and comes back in front when Keetra becomes active.
        window?.makeKeyAndOrderFront(nil)
        // macOS can turn activation down. Ordering the window front still puts the notice in view.
        window?.orderFrontRegardless()
      }
      .buttonStyle(ControlButtonStyle(kind: .primary))
      .help("Show what to do in the Keetra window")
      Button(action: model.dismissProblem) {
        Image(systemName: "xmark")
          .accessibilityLabel("Dismiss")
          .frame(width: 28, height: 28)
          .contentShape(.rect)
      }
      .buttonStyle(.borderless)
      .help("Dismiss")
    }
    .padding(.leading, 16)
    .padding(.trailing, 4)
    .padding(.vertical, 8)
    .background {
      Capsule().fill(Color.surfaceCard).shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
    .overlay { Capsule().strokeBorder(Color.outlineStrong) }
  }
}

private struct RecordingHUD: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys
  @State private var hasJustStarred = false

  var body: some View {
    HStack(spacing: 16) {
      RecordingControls(model: model)
      Rectangle().fill(Color.outline).frame(width: 1, height: 18)
      Group {
        if let text = latestText {
          Text(text).foregroundStyle(Color.onSurface)
        } else {
          Text("Listening…").foregroundStyle(Color.onSurfaceMuted)
        }
      }
      .font(.bodySmall)
      .lineLimit(1)
      .truncationMode(.head)
      .frame(width: 246, alignment: .leading)
      HStack(spacing: 8) {
        Button {
          model.star()
        } label: {
          Image(systemName: hasJustStarred ? "star.fill" : "star")
            .foregroundStyle(hasJustStarred ? Color.accent : Color.onSurface)
            .accessibilityLabel("Star this moment")
        }
        .buttonStyle(IconButtonStyle())
        .help(hotkeys.tooltip("Star this moment", for: .star))
        ScreenshotButton(model: model)
      }
    }
    .task(id: stars) {
      guard stars > 0 else { return }
      hasJustStarred = true
      AccessibilityNotification.Announcement("Starred").post()
      guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      hasJustStarred = false
    }
  }

  private var entries: [Entry] { model.recordingCapture?.entries ?? [] }
  private var stars: Int { entries.count { $0.content == .star } }

  private var latestText: String? {
    guard case .transcript(let text)? = entries.last(where: \.isTranscript)?.content else {
      return nil
    }
    return text
  }
}

private struct ScreenshotButton: View {
  let model: CaptureModel
  @Environment(GlobalHotkeys.self) private var hotkeys

  var body: some View {
    Button {
      Task { await model.takeScreenshot() }
    } label: {
      Image(systemName: "camera.viewfinder").accessibilityLabel("Take a screenshot")
    }
    .buttonStyle(IconButtonStyle())
    .disabled(model.additionTarget == nil || model.isTakingScreenshot)
    .help(help)
  }

  private var help: String {
    if model.additionTarget != nil {
      hotkeys.tooltip("Take a screenshot", for: .screenshot)
    } else if model.selectedCapture != nil {
      "This capture is damaged, so nothing can be added to it"
    } else {
      "Open a capture or start recording to add a screenshot"
    }
  }
}
