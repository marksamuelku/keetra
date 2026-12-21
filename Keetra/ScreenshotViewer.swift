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
  /// The picture's size at zoom 1.
  @State private var fittedSize = CGSize.zero
  @State private var areaSize = CGSize.zero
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
          iconButton("Previous screenshot", symbol: "chevron.left") { show(index - 1) }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(index == 0)
            .help("Previous screenshot (←)")
          iconButton("Next screenshot", symbol: "chevron.right") { show(index + 1) }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(index == screenshots.count - 1)
            .help("Next screenshot (→)")
        }
        iconButton("Zoom out", symbol: "minus.magnifyingglass") { setZoom(zoom / 1.5) }
          .keyboardShortcut("-")
          .disabled(zoom == 1)
          .help("Zoom out (⌘−)")
        iconButton("Zoom in", symbol: "plus.magnifyingglass") { setZoom(zoom * 1.5) }
          .keyboardShortcut("+")
          .disabled(zoom == Self.maxZoom)
          .help("Zoom in (⌘+)")
          // ⌘+ is typed without Shift too, as ⌘=.
          .background {
            Button("Zoom in") { setZoom(zoom * 1.5) }.keyboardShortcut("=").hidden()
          }
        iconButton("Fit to window", symbol: "arrow.down.right.and.arrow.up.left") { setZoom(1) }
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
        .onGeometryChange(for: CGSize.self, of: \.size) { areaSize = $0 }
        .clipped()
        // Clipping hides the zoomed picture outside this area, but it would still take the
        // toolbar's clicks. So the area takes the gestures, and the picture takes none.
        .allowsHitTesting(false)
        .background {
          Color.clear.contentShape(.rect)
            .gesture(
              MagnifyGesture()
                .updating($pinch) { value, pinch, _ in pinch = value.magnification }
                .onEnded { setZoom(zoom * $0.magnification) }
            )
            .simultaneousGesture(
              DragGesture()
                .updating($drag) { value, drag, _ in drag = value.translation }
                .onEnded { offset = pan(by: $0.translation, at: zoom) }
            )
        }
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

  private func iconButton(
    _ title: String, symbol: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Label(title, systemImage: symbol).frame(width: 28, height: 28).contentShape(.rect)
    }
  }

  @ViewBuilder private var pictureView: some View {
    switch picture {
    case .loaded(let image):
      Image(nsImage: image).resizable().scaledToFit()
        .onGeometryChange(for: CGSize.self, of: \.size) { fittedSize = $0 }
        .scaleEffect(liveZoom)
        .offset(pan(by: drag, at: liveZoom))
        .accessibilityLabel("Screenshot \(index + 1) of \(screenshots.count)")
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

  private var liveZoom: CGFloat { Self.clampedZoom(zoom * pinch) }

  private func setZoom(_ newZoom: CGFloat) {
    let clamped = Self.clampedZoom(newZoom)
    offset = pan(by: .zero, at: clamped)
    zoom = clamped
  }

  /// Scales the pan with the zoom, so the part in the middle stays there.
  private func pan(by translation: CGSize, at newZoom: CGFloat) -> CGSize {
    let scale = newZoom / zoom
    return Self.clampedPan(
      CGSize(
        width: (offset.width + translation.width) * scale,
        height: (offset.height + translation.height) * scale),
      picture: CGSize(width: fittedSize.width * newZoom, height: fittedSize.height * newZoom),
      area: areaSize)
  }

  private static func clampedZoom(_ zoom: CGFloat) -> CGFloat { min(max(zoom, 1), maxZoom) }

  /// Stops at the picture's edges. A side that fits in the area stays centred.
  static func clampedPan(_ pan: CGSize, picture: CGSize, area: CGSize) -> CGSize {
    let limit = CGSize(
      width: max(0, (picture.width - area.width) / 2),
      height: max(0, (picture.height - area.height) / 2))
    return CGSize(
      width: min(max(pan.width, -limit.width), limit.width),
      height: min(max(pan.height, -limit.height), limit.height))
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
      // A very wide screenshot's thumbnail is only a few points high.
      .frame(minHeight: 24)
      .contentShape(.rect)
      .focusable()
      .focused($isFocused)
      .onTapGesture(perform: open)
      .onKeyPress(keys: [.space, .return]) { _ in
        open()
        return .handled
      }
      .accessibilityRepresentation {
        Button("Open screenshot \(index + 1) of \(screenshots.count)", action: open)
      }
  }

  private func open() {
    openScreenshot.wrappedValue = .init(screenshots: screenshots, index: index) {
      isFocused = true
    }
  }
}
