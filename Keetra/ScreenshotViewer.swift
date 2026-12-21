import SwiftUI

extension EnvironmentValues {
  /// The screenshot open over the whole window.
  @Entry var openScreenshot: Binding<ScreenshotViewer.Opening?> = .constant(nil)
}

struct ScreenshotViewer: View {
  private enum Picture {
    case loading
    case loaded(NSImage)
    case unreadable
  }

  struct Opening {
    /// Every screenshot of the capture, in timeline order.
    let screenshots: [URL]
    let index: Int
    /// Runs after the viewer closes, to give the focus back to the thumbnail that opened it.
    let returnFocus: @MainActor @Sendable () -> Void
  }

  let screenshots: [URL]
  let close: () -> Void
  @State private var index: Int
  @State private var picture = Picture.loading
  @State private var zoom: CGFloat = 1
  @State private var offset = CGSize.zero
  @GestureState private var pinch: CGFloat = 1
  @GestureState private var drag = CGSize.zero
  @FocusState private var isFocused: Bool

  init(opening: Opening, close: @escaping () -> Void) {
    screenshots = opening.screenshots
    self.close = close
    _index = State(initialValue: opening.index)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Text("Screenshot \(index + 1) of \(screenshots.count)").font(.titleText)
        Spacer()
        if screenshots.count > 1 {
          Button("Previous screenshot", systemImage: "chevron.left") { show(index - 1) }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(index == 0)
            .help("Previous screenshot (←)")
          Button("Next screenshot", systemImage: "chevron.right") { show(index + 1) }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(index == screenshots.count - 1)
            .help("Next screenshot (→)")
        }
        Button("Zoom out", systemImage: "minus.magnifyingglass") { setZoom(zoom / 1.5) }
          .keyboardShortcut("-")
          .disabled(zoom == 1)
          .help("Zoom out (⌘−)")
        Button("Zoom in", systemImage: "plus.magnifyingglass") { setZoom(zoom * 1.5) }
          .keyboardShortcut("+")
          .disabled(zoom == Self.maxZoom)
          .help("Zoom in (⌘+)")
          // ⌘+ is typed without Shift too, as ⌘=.
          .background {
            Button("Zoom in") { setZoom(zoom * 1.5) }.keyboardShortcut("=").hidden()
          }
        Button("Fit to window", systemImage: "arrow.down.right.and.arrow.up.left") { setZoom(1) }
          .keyboardShortcut("0")
          .disabled(zoom == 1)
          .help("Fit to window (⌘0)")
        Button("Close", action: close)
          .keyboardShortcut(.cancelAction)
          .buttonStyle(CapsuleButtonStyle(kind: .record))
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.borderless)
      .padding(.horizontal, 24)
      .padding(.vertical, 12)
      Rectangle().fill(Color.outline).frame(height: 1)
      pictureView
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .clipped()
    }
    .background(Color.surface, ignoresSafeAreaEdges: .all)
    .focusable()
    .focusEffectDisabled()
    .focused($isFocused)
    .onAppear { isFocused = true }
    .task(id: index) {
      picture = .loading
      let file = screenshots[index]
      // AsyncImage never fails on a missing file: it shows its placeholder for good.
      let data = await Task.detached { try? Data(contentsOf: file) }.value
      // A slow file must not replace the one the person moved on to.
      guard !Task.isCancelled else { return }
      picture = data.flatMap(NSImage.init(data:)).map(Picture.loaded) ?? .unreadable
    }
    .accessibilityAddTraits(.isModal)
  }

  @ViewBuilder private var pictureView: some View {
    switch picture {
    case .loaded(let image):
      Image(nsImage: image).resizable().scaledToFit()
        .scaleEffect(min(max(zoom * pinch, 1), Self.maxZoom))
        .offset(
          x: offset.width + drag.width, y: offset.height + drag.height
        )
        .accessibilityLabel("Screenshot \(index + 1) of \(screenshots.count)")
        .gesture(
          MagnifyGesture()
            .updating($pinch) { value, pinch, _ in pinch = value.magnification }
            .onEnded { setZoom(zoom * $0.magnification) }
        )
        .simultaneousGesture(
          DragGesture()
            .updating($drag) { value, drag, _ in if zoom > 1 { drag = value.translation } }
            .onEnded { value in
              guard zoom > 1 else { return }
              offset.width += value.translation.width
              offset.height += value.translation.height
            }
        )
    case .unreadable:
      VStack(spacing: 8) {
        Text("This screenshot can't be shown").font(.headlineMedium)
        Text("Its file was moved, deleted or damaged.")
          .font(.bodyText)
          .foregroundStyle(Color.onSurfaceMuted)
      }
      .multilineTextAlignment(.center)
    case .loading:
      ProgressView()
    }
  }

  private static let maxZoom: CGFloat = 8

  private func show(_ newIndex: Int) {
    index = newIndex
    setZoom(1)
  }

  private func setZoom(_ newZoom: CGFloat) {
    let clamped = min(max(newZoom, 1), Self.maxZoom)
    // Scales the pan with the zoom, so the part in the middle stays there.
    let scale = clamped == 1 ? 0 : clamped / zoom
    offset = CGSize(width: offset.width * scale, height: offset.height * scale)
    zoom = clamped
  }
}

/// A timeline thumbnail that opens the screenshot viewer.
struct ScreenshotThumbnail: View {
  let screenshots: [URL]
  let index: Int
  @Environment(\.openScreenshot) private var openScreenshot
  @FocusState private var isFocused: Bool

  var body: some View {
    Thumbnail(image: screenshots[index], width: 56)
      .focusable()
      .focused($isFocused)
      .onTapGesture(perform: open)
      .onKeyPress(keys: [.space, .return]) { _ in
        open()
        return .handled
      }
      .accessibilityRepresentation {
        Button("Open screenshot", action: open)
      }
  }

  private func open() {
    openScreenshot.wrappedValue = .init(screenshots: screenshots, index: index) {
      isFocused = true
    }
  }
}
