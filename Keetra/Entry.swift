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

  /// Seconds from the start of the capture's audio.
  let time: TimeInterval
  let content: Content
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
      let longestRun = path.longestRun(of: "`")
      let fence = String(repeating: "`", count: longestRun + 1)
      let padding = longestRun > 0 ? " " : ""
      return "\(fence)\(padding)\(path)\(padding)\(fence)"
    }
    let blocks = entries.map { entry in
      let time = "[\(entry.time.timestamp)]"
      switch entry.content {
      case .transcript(let text): return "\(time) \(text)".closingCodeBlock
      // On its own lines, so a pasted code block or list keeps its Markdown.
      case .note(let text): return "\(time) Typed note:\n\n\(text)".closingCodeBlock
      case .file(let path, _): return "\(time) File: \(code(path))"
      case .screenshot(let path): return "\(time) Screenshot: \(code(path))"
      case .star: return "\(time) Starred"
      }
    }
    return (["# Capture \(start)"] + blocks).joined(separator: "\n\n") + "\n"
  }
}

extension String {
  fileprivate func longestRun(of character: Character) -> Int {
    split { $0 != character }.map(\.count).max() ?? 0
  }

  /// Without the closing fence, a code block left open takes in every entry after it.
  fileprivate var closingCodeBlock: String {
    guard leavesCodeBlockOpen else { return self }
    // A closing fence can be longer than the opening one, so the longest run always closes it.
    let backticks = self + "\n" + String(repeating: "`", count: longestRun(of: "`"))
    // Backticks don't close a block opened with tildes: they are more code.
    return backticks.leavesCodeBlockOpen
      ? self + "\n" + String(repeating: "~", count: longestRun(of: "~")) : backticks
  }

  /// Asks the Markdown parser, because a fence in a list or a quote ends with it.
  private var leavesCodeBlockOpen: Bool {
    guard contains("```") || contains("~~~") else { return false }
    let parsed = try? AttributedString(
      markdown: self + "\n\nNext entry", options: .init(interpretedSyntax: .full))
    return parsed?.runs.last?.presentationIntent?.components.contains {
      if case .codeBlock = $0.kind { true } else { false }
    } ?? false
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
