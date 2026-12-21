import SwiftUI

extension EnvironmentValues {
  /// The screenshot open over the whole window.
  @Entry var openScreenshot: Binding<ScreenshotViewer.Opening?> = .constant(nil)
  /// The screenshot whose thumbnail has the focus.
  @Entry var focusedScreenshot: FocusState<ScreenshotViewer.Opening?>.Binding?
}

struct ScreenshotViewer: View {
  private enum Picture {
    case loading
    case loaded(NSImage)
    case unreadable
  }

  struct Opening: Hashable {
    let capture: Capture.ID
    /// Its place among the capture's screenshots.
    let index: Int
  }

  let model: CaptureModel
  let capture: Capture.ID
  let close: () -> Void
  @State private var screenshots: [URL]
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

  init(model: CaptureModel, opening: Opening, close: @escaping () -> Void) {
    self.model = model
    capture = opening.capture
    self.close = close
    _screenshots = State(initialValue: model.capture(opening.capture)?.screenshots ?? [])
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
          // AppKit takes these before `onKeyPress` below, and moves the focus behind the viewer.
          .background {
            Button("Keep focus") {}.keyboardShortcut(.tab, modifiers: .control).hidden()
            Button("Keep focus") {}.keyboardShortcut(.tab, modifiers: [.control, .shift]).hidden()
          }
        Button("Fit to window", systemImage: "arrow.down.right.and.arrow.up.left") { setZoom(1) }
          .keyboardShortcut("0")
          .disabled(zoom == 1)
          .help("Fit to window (⌘0)")
        Button("Close", action: close)
          .keyboardShortcut(.cancelAction)
          .buttonStyle(ControlButtonStyle(kind: .secondary))
      }
      .buttonStyle(IconButtonStyle())
      .padding(.horizontal, 24)
      .padding(.vertical, 12)
      Rectangle().fill(Color.outline).frame(height: 1)
      // The viewer covers the notice in the capture pane.
      if let problem = model.problem {
        ProblemNotice(problem: problem, dismiss: model.dismissProblem)
          .padding([.horizontal, .top], 24)
          .layoutPriority(1)
      }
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
    // Tab and Shift-Tab would move the focus to the views behind the viewer, even to disabled or
    // hidden ones. The toolbar's buttons all have their own shortcuts.
    .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { _ in .handled }
    .onAppear { isFocused = true }
    .onChange(of: model.capture(capture)?.screenshots ?? []) { _, current in
      // The capture is gone while Stop saves it, and a restored backup can hold fewer. The open
      // picture must stay in the list.
      if current.count >= screenshots.count { screenshots = current }
    }
    // The list is empty when the viewer opens while Stop saves the capture.
    .task(id: screenshots.indices.contains(index) ? index : nil) {
      picture = .loading
      guard screenshots.indices.contains(index) else { return }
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
        .onGeometryChange(for: CGSize.self, of: \.size) { fittedSize = $0 }
        .scaleEffect(liveZoom)
        .offset(pan(by: drag, at: liveZoom))
        .accessibilityLabel("Screenshot \(index + 1) of \(screenshots.count)")
    case .unreadable:
      VStack(spacing: 8) {
        Text("This screenshot can't be shown").font(.titleText)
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
    // The window may have shrunk since the last drag, which leaves the offset past the edge.
    let start = reachable(offset, at: zoom)
    return reachable(
      CGSize(
        width: (start.width + translation.width) * scale,
        height: (start.height + translation.height) * scale),
      at: newZoom)
  }

  private func reachable(_ pan: CGSize, at zoom: CGFloat) -> CGSize {
    Self.clampedPan(
      pan, picture: CGSize(width: fittedSize.width * zoom, height: fittedSize.height * zoom),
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

private struct IconButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    IconButton(configuration: configuration)
  }

  private struct IconButton: View {
    let configuration: Configuration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
      configuration.label
        .labelStyle(.iconOnly)
        .foregroundStyle(Color.onSurface)
        .frame(width: 28, height: 28)
        .background(
          Color.onSurface.opacity(
            configuration.isPressed ? 0.12 : isHovered && isEnabled ? 0.06 : 0),
          in: .circle
        )
        .opacity(isEnabled ? 1 : 0.5)
        .contentShape(.interaction, .rect)
        .contentShape(.focusEffect, .circle)
        .onHover { isHovered = $0 }
    }
  }
}

/// A timeline thumbnail that opens the screenshot viewer.
struct ScreenshotThumbnail: View {
  let capture: Capture.ID
  let screenshots: [URL]
  let index: Int
  @Environment(\.openScreenshot) private var openScreenshot
  @Environment(\.focusedScreenshot) private var focusedScreenshot

  var body: some View {
    if let focusedScreenshot {
      thumbnail.focused(focusedScreenshot, equals: opening)
    } else {
      thumbnail
    }
  }

  private var thumbnail: some View {
    // The height keeps a tall screenshot from filling the pane.
    Thumbnail(
      image: screenshots[index], maxSize: CGSize(width: 236, height: 320), radius: Radius.medium
    )
    // A very wide screenshot's thumbnail is only a few points high.
    .frame(minHeight: 24)
    .contentShape(.interaction, .rect)
    .contentShape(.focusEffect, .rect(cornerRadius: Radius.medium))
    .focusable()
    .onTapGesture(perform: open)
    .onKeyPress(keys: [.space, .return]) { _ in
      open()
      return .handled
    }
    .accessibilityRepresentation {
      Button("Open screenshot \(index + 1) of \(screenshots.count)", action: open)
    }
  }

  private var opening: ScreenshotViewer.Opening { .init(capture: capture, index: index) }

  private func open() { openScreenshot.wrappedValue = opening }
}
