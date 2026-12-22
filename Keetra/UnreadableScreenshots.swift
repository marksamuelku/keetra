import AppKit

/// What the thumbnails found out about their files. It can't be a state of the thumbnail: when a row
/// comes back into view, `List` can make it again with a new state and without running its task.
@MainActor @Observable
final class UnreadableScreenshots {
  static let shared = UnreadableScreenshots()

  private var files: Set<URL> = []

  func contains(_ file: URL) -> Bool { files.contains(file) }

  func check(_ file: URL) async {
    let isUnreadable = await Task.detached { Self.picture(at: file) == nil }.value
    // Every write makes all thumbnails update.
    guard isUnreadable != files.contains(file) else { return }
    if isUnreadable { files.insert(file) } else { files.remove(file) }
  }

  /// Nil when the file is missing or damaged. A file cut off in the middle still shows its first part.
  nonisolated static func picture(at file: URL) -> NSImage? {
    // Not by its URL: ImageIO would write the path of a missing file to the system log.
    guard let data = try? Data(contentsOf: file), let picture = NSImage(data: data),
      // False when the file ends right after its header.
      picture.isValid
    else { return nil }
    return picture
  }
}
