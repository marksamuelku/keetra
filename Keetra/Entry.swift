import Foundation

struct Entry: Codable, Equatable, Sendable {
  enum Content: Codable, Equatable, Sendable {
    case transcript(text: String)
    case note(text: String)
    /// The path is relative to the capture's folder. A folder has no size.
    case file(path: String, size: Int64?)
    /// The path is relative to the capture's folder.
    case screenshot(path: String)
    case star
  }

  /// Seconds from the start of the capture's audio. 0 in a capture without a recording.
  let time: TimeInterval
  let content: Content

  /// What a search finds the entry by.
  var searchableText: String? {
    switch content {
    case .transcript(let text), .note(let text): text
    case .file(let path, _): URL(filePath: path).lastPathComponent
    case .screenshot, .star: nil
    }
  }
}

extension Capture {
  /// Where an entry goes when it is added after the recording.
  var endTime: TimeInterval {
    let lastEntry = entries.last?.time ?? 0
    return max(duration ?? 0, lastEntry)
  }

  /// Every entry in time order. File paths start with `root`, and are relative to the capture's
  /// folder without it.
  func markdown(root: URL? = nil) -> String {
    let start = startedAt.formatted(
      Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: .current)
        .year().month().day().time(includingFractionalSeconds: false))
    func code(_ path: String) -> String {
      let path = root?.appending(path: path).path ?? path
      // Only a fence longer than every run of backticks in the path keeps the path whole.
      let longestRun = path.longestRun(of: UInt8(ascii: "`"))
      let fence = String(repeating: "`", count: longestRun + 1)
      let padding = longestRun > 0 ? " " : ""
      return "\(fence)\(padding)\(path)\(padding)\(fence)"
    }
    let blocks = entries.map { entry in
      let time = "[\(entry.time.timestamp)]"
      // Without a recording, every one would read 0:00.
      let prefix = hasRecording ? "\(time) " : ""
      switch entry.content {
      // On its own lines, so a pasted code block or list keeps its Markdown.
      case .transcript(let text) where text.contains(where: \.isNewline):
        return "\(time)\n\n\(text)".closingCodeBlock
      case .transcript(let text): return "\(time) \(text)"
      case .note(let text): return "\(prefix)Typed note:\n\n\(text)".closingCodeBlock
      case .file(let path, _): return "\(prefix)File: \(code(path))"
      case .screenshot(let path): return "\(prefix)Screenshot: \(code(path))"
      case .star: return "\(time) Starred"
      }
    }
    let heading =
      if damagedFiles.contains(.metadata) {
        "# Capture, start date unknown"
      } else if let name {
        "# \(name)\n\nCaptured \(start)"
      } else {
        "# Capture \(start)"
      }
    return ([heading] + blocks).joined(separator: "\n\n") + "\n"
  }
}

extension String {
  /// Counts bytes, because a joining character after the run is one Character with its end.
  fileprivate func longestRun(of byte: UInt8) -> Int {
    utf8.split { $0 != byte }.map(\.count).max() ?? 0
  }

  /// Results of `closingCodeBlock`. Live text saves every note again at each update, on the main
  /// thread, and parsing a long one takes tens of milliseconds. `NSCache` is thread-safe.
  nonisolated(unsafe) private static let closedCodeBlocks = NSCache<NSString, NSString>()

  /// Without the closing fence, a code block left open takes in every entry after it.
  fileprivate var closingCodeBlock: String {
    let key = self as NSString
    if let closed = Self.closedCodeBlocks.object(forKey: key) { return closed as String }
    let closed = parsedClosingCodeBlock
    Self.closedCodeBlocks.setObject(closed as NSString, forKey: key)
    return closed
  }

  private var parsedClosingCodeBlock: String {
    let backticks = longestRun(of: UInt8(ascii: "`"))
    let tildes = longestRun(of: UInt8(ascii: "~"))
    guard max(backticks, tildes) >= 3, leavesCodeBlockOpen else { return self }
    // A closing fence can be longer than the opening one, so the longest run always closes it.
    let closed = self + "\n" + String(repeating: "`", count: backticks)
    // Backticks don't close a block opened with tildes: they are more code.
    return closed.leavesCodeBlockOpen
      ? self + "\n" + String(repeating: "~", count: tildes) : closed
  }

  /// Asks the Markdown parser, because a fence in a list or a quote ends with it.
  private var leavesCodeBlockOpen: Bool {
    // Not `AttributedString`: it took 9 times as long on a 120 KB note.
    guard
      let parsed = try? NSAttributedString(
        markdown: Data("\(self)\n\nNext entry".utf8), options: .init(interpretedSyntax: .full),
        baseURL: nil),
      let intent = parsed.attribute(
        .presentationIntentAttributeName, at: parsed.length - 1, effectiveRange: nil)
        as? PresentationIntent
    else { return false }
    return intent.components.contains { if case .codeBlock = $0.kind { true } else { false } }
  }
}

extension TimeInterval {
  /// The same in every language and region, because agents read it in `capture.md`.
  var timestamp: String {
    // Rounded before choosing the pattern, so 3599.7 s doesn't become "60:00".
    let seconds = rounded()
    return Duration.seconds(seconds).formatted(
      .time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond)
        .locale(Locale(identifier: "en_US_POSIX")))
  }
}
