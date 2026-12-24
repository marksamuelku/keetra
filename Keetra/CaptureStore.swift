import Foundation
import os

/// Reads and writes the capture folders, which are the only record of what was captured.
struct CaptureStore: Sendable {
  private struct Metadata: Codable {
    let startedAt: Date
    /// Missing until the person gives one.
    var name: String?
    var duration: TimeInterval?
    /// False in a capture without a recording, and missing in every other one. A missing `duration` can't
    /// say it: a crash during a recording leaves that out too.
    var hasRecording: Bool?
  }

  /// `entries.json` is missing or can't be read.
  struct UnreadableEntries: LocalizedError {
    let cause: any Error

    var errorDescription: String? { "The capture's entries.json is missing, damaged or locked." }
  }

  /// The capture's folder was renamed, and another capture's folder was given its name.
  struct OtherCapture: LocalizedError {
    var errorDescription: String? { "Another capture's folder now has this capture's name." }
  }

  /// The file numbers of the captures folder and of a capture's folder in it. They stay the same when
  /// a folder is renamed or moved, and differ for a new one made in its place.
  struct Place: Sendable {
    fileprivate let root: Int?
    fileprivate let folder: Int?
  }

  private static let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "captures")

  let root: URL

  func create(startedAt: Date, hasRecording: Bool = true) throws -> Capture {
    let time = startedAt.formatted(
      Date.VerbatimFormatStyle(
        format: """
          \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \
          \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\
          \(minute: .twoDigits).\(second: .twoDigits)
          """,
        timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    // Two captures can share a second, or an hour when the clocks go back.
    let folder = root.appending(path: "\(time) \(UUID().uuidString.prefix(4))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var capture = Capture(folder: folder, startedAt: startedAt, hasRecording: hasRecording)
    capture.place = try? place(of: capture)
    try write(Metadata(startedAt: startedAt, hasRecording: hasRecording ? nil : false), to: folder)
    return capture
  }

  /// Deletes the folder of a capture that nothing was put into. Returns false, and deletes nothing, when
  /// the folder holds something after all, such as a file the person put there in Finder, a name or text
  /// that another app wrote into Keetra's files, or a note that another copy of Keetra kept at its quit.
  func removeEmpty(_ capture: Capture) throws -> Bool {
    try checkSameFolder(of: capture)
    let own: Set = [
      "capture.json", "entries.json", "capture.md", "files", "screenshots",
      // Finder makes it when the person opens the folder.
      ".DS_Store",
    ]
    let items = try FileManager.default.subpathsOfDirectory(atPath: capture.folder.path)
    guard own.isSuperset(of: items), try entries(in: capture.folder).isEmpty,
      try metadata(in: capture.folder).name == nil,
      try !items.contains("capture.md")
        || Data(contentsOf: markdownFile(in: capture.folder)) == Data(capture.markdown().utf8)
    else { return false }
    try FileManager.default.removeItem(at: capture.folder)
    return true
  }

  /// Whether the list will show any capture, without reading them. Throws when the captures folder
  /// can't be read.
  func hasCaptures() throws -> Bool {
    guard FileManager.default.fileExists(atPath: root.path) else { return false }
    return try folderNames().contains {
      FileManager.default.fileExists(atPath: metadataFile(in: root.appending(path: $0)).path)
    }
  }

  func captures() async throws -> [Capture] {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return try FileManager.default
      .contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
      .compactMap { folder in
        // A person can keep other folders here.
        guard FileManager.default.fileExists(atPath: metadataFile(in: folder).path) else {
          return nil
        }
        var capture: Capture
        do {
          let metadata = try metadata(in: folder)
          capture = Capture(folder: folder, startedAt: metadata.startedAt)
          capture.name = metadata.name.flatMap(Capture.name)
          // Any tool can edit the file, and formatting an absurd duration traps. 1e9 s is 31 years.
          capture.duration = metadata.duration.flatMap { (0..<1e9).contains($0) ? $0 : nil }
          capture.hasRecording = metadata.hasRecording ?? true
        } catch {
          Self.logger.error("Couldn't read a capture's metadata: \(error)")
          let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
          capture = Capture(folder: folder, startedAt: created ?? .distantPast)
          capture.damagedFiles.insert(.metadata)
        }
        capture.place = try? place(of: capture)
        capture.draft = (try? String(contentsOf: draftFile(in: folder), encoding: .utf8)) ?? ""
        do {
          capture.entries = try entries(in: folder)
        } catch {
          Self.logger.error("Couldn't read a capture's entries: \(error)")
          capture.damagedFiles.insert(.entries)
        }
        // Before the raw transcript is read, because this puts it in place. It writes `capture.md`,
        // which can be the only good copy left in a damaged capture.
        if capture.damagedFiles.isEmpty {
          capture.entries = finishSavingTranscript(of: capture)
        }
        do {
          capture.rawTranscript = try JSONDecoder().decode(
            [Entry].self, from: Data(contentsOf: rawTranscriptFile(in: folder)))
        } catch CocoaError.fileReadNoSuchFile {
          // The final pass hasn't run yet.
        } catch {
          Self.logger.error("Couldn't read a raw transcript: \(error)")
        }
        return capture
      }
  }

  /// Reads the files again. One that is damaged after a launch isn't noticed otherwise.
  func damagedFiles(in folder: URL) -> Set<Capture.DamagedFile> {
    var damaged: Set<Capture.DamagedFile> = []
    if FileManager.default.fileExists(atPath: metadataFile(in: folder).path),
      (try? metadata(in: folder)) == nil
    {
      damaged.insert(.metadata)
    }
    if (try? entries(in: folder)) == nil { damaged.insert(.entries) }
    return damaged
  }

  private func folderNames() throws -> Set<String> {
    try Set(FileManager.default.contentsOfDirectory(atPath: root.path))
  }

  /// Throws when the folder now holds another capture.
  func place(of capture: Capture) throws -> Place {
    try checkFolder(of: capture)
    return try Place(root: fileNumber(of: root), folder: fileNumber(of: capture.folder))
  }

  /// Whether the capture's folder left the captures folder it was in at `place`. False when it was only
  /// renamed, or when that captures folder itself is away. Throws when the captures folder can't be
  /// read, such as on a drive that is ejected.
  func isDeleted(_ capture: Capture, lastAt place: Place) throws -> Bool {
    let folders = try foldersByNumber()
    guard try fileNumber(of: root) == place.root, !holds(capture, in: folders.values) else {
      return false
    }
    return !folders.keys.contains { $0 == place.folder }
  }

  /// The folder that each capture has now, by the capture's old ID. Follows folders that were renamed,
  /// and leaves out captures whose folder is gone. A capture in `waiting` keeps its old folder, also when
  /// that is gone, until another capture's folder takes the name. No two captures get the same folder.
  func currentFolders(of captures: [Capture], waiting: Set<Capture.ID>) throws -> [Capture.ID: URL]
  {
    let numbered = try foldersByNumber()
    var found: [Capture.ID: URL] = [:]
    for capture in captures {
      guard let number = capture.place?.folder, let folder = numbered[number] else { continue }
      var moved = capture
      moved.folder = folder
      // Some drives give a deleted folder's number to a new one.
      if moved.id == capture.id || (try? checkFolder(of: moved)) != nil {
        found[capture.id] = folder
      }
    }
    // A folder restored from a backup has another number.
    let followed = Set(found.values.map(\.lastPathComponent))
    for capture in captures where found[capture.id] == nil && !followed.contains(capture.id) {
      if holds(capture, in: numbered.values) { found[capture.id] = capture.folder }
    }

    var folders = found.filter { !waiting.contains($0.key) }
    var staying = waiting
    // One that has to move can take the name of the next.
    while let taken = folders.values.map(\.lastPathComponent)
      .first(where: { staying.contains($0) && found[$0] != nil })
    {
      staying.remove(taken)
      folders[taken] = found[taken]
    }
    // The rest have no folder to move to, and their text can be only in memory.
    folders = folders.filter { !staying.contains($0.value.lastPathComponent) }
    for capture in captures where staying.contains(capture.id) {
      folders[capture.id] = capture.folder
    }
    return folders
  }

  private func holds(_ capture: Capture, in folders: some Sequence<URL>) -> Bool {
    folders.contains { $0.lastPathComponent == capture.id }
      && (try? checkFolder(of: capture)) != nil
  }

  private func foldersByNumber() throws -> [Int: URL] {
    var folders: [Int: URL] = [:]
    for name in try folderNames() {
      let folder = root.appending(path: name)
      if let number = try fileNumber(of: folder) { folders[number] = folder }
    }
    return folders
  }

  private func fileNumber(of folder: URL) throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: folder.path)[.systemFileNumber] as? Int
  }

  /// Returns where the capture's folder is now. Its unsent note goes along, for a Put Back in Finder.
  func moveToTrash(_ capture: Capture) throws -> URL? {
    try checkSameFolder(of: capture)
    try saveDraft(capture.draft, of: capture)
    var trashed: NSURL?
    try FileManager.default.trashItem(at: capture.folder, resultingItemURL: &trashed)
    return trashed as URL?
  }

  /// Saves the length of a recording that has stopped.
  func finish(_ capture: Capture, duration: TimeInterval) throws {
    try checkFolder(of: capture)
    try write(
      Metadata(startedAt: capture.startedAt, name: capture.name, duration: duration),
      to: capture.folder)
  }

  /// Saves the name in `capture.json`, and in `capture.md` as its title. Returns all of the capture's
  /// entries. Like `add`, it must not run twice at once for one capture.
  @discardableResult
  func rename(_ capture: Capture, to name: String?) throws -> [Entry] {
    try checkFolder(of: capture)
    var metadata = try metadata(in: capture.folder)
    let saved = try entries(in: capture.folder)
    var renamed = capture
    renamed.name = name
    metadata.name = name
    do {
      let entries = try savedAndHeldEntries(of: capture)
      try write(entries, to: renamed)
      // Last, because this file decides the name.
      try write(metadata, to: capture.folder)
      return entries
    } catch {
      var unchanged = capture
      unchanged.entries = saved
      // Only this file, because a locked `entries.json` would fail again.
      try Data(unchanged.markdown().utf8)
        .write(to: markdownFile(in: capture.folder), options: .atomic)
      throw error
    }
  }

  /// Saves the entry and returns all of the capture's entries. It must not run twice at once for one
  /// capture, or one of the two entries is lost.
  func add(_ entry: Entry, to capture: Capture) throws -> [Entry] {
    var entries = try savedAndHeldEntries(of: capture)
    entries.insertInTimeOrder(entry)
    try writeChange(entries, to: capture)
    return entries
  }

  /// Keeps the live chunks until the final pass replaces them, or for good when Keetra quits first.
  /// Returns all of the capture's entries. Like `add`, it must not run twice at once for one capture.
  @discardableResult
  func saveChunks(_ chunks: [Entry], to capture: Capture) throws -> [Entry] {
    let entries = try savedAndHeldEntries(of: capture).replacingTranscript(with: chunks)
    try write(entries, to: capture)
    return entries
  }

  /// Saves the final pass's output as the raw transcript, puts it in the timeline and returns all of
  /// the capture's entries. Like `add`, it must not run twice at once for one capture. When it fails
  /// halfway or is cut off, the next `captures()` that finds the capture undamaged finishes it.
  func saveTranscript(_ transcript: [Entry], to capture: Capture) throws -> [Entry] {
    try checkFolder(of: capture)
    let unfinished = unfinishedTranscriptFile(in: capture.folder)
    // Before the entries are read, or a damaged `entries.json` would leave the transcript in memory.
    // With the rest of the timeline, which a backup restored after a quit can miss.
    try encode(capture.entries.replacingTranscript(with: transcript))
      .write(to: unfinished, options: .atomic)
    let entries = try savedAndHeldEntries(of: capture).replacingTranscript(with: transcript)
    try write(entries, to: capture)
    try encode(transcript).write(to: rawTranscriptFile(in: capture.folder), options: .atomic)
    // Last, because this file tells `captures()` that the timeline can miss the transcript.
    try FileManager.default.removeItem(at: unfinished)
    return entries
  }

  /// Puts the person's text in the transcript entry at `time` and returns all of the capture's
  /// entries. The raw transcript doesn't change. Like `add`, it must not run twice at once for one
  /// capture.
  func editTranscript(at time: TimeInterval, to text: String, in capture: Capture) throws
    -> [Entry]
  {
    let entries = try savedAndHeldEntries(of: capture).map { entry in
      entry.isTranscript && entry.time == time
        ? Entry(time: time, content: .transcript(text: text)) : entry
    }
    try writeChange(entries, to: capture)
    return entries
  }

  private func finishSavingTranscript(of capture: Capture) -> [Entry] {
    let unfinished = unfinishedTranscriptFile(in: capture.folder)
    guard FileManager.default.fileExists(atPath: unfinished.path) else { return capture.entries }
    do {
      var held = capture
      held.entries = try entries(from: unfinished)
      return try saveTranscript(held.entries.filter(\.isTranscript), to: held)
    } catch {
      Self.logger.error("Couldn't finish saving a transcript: \(error)")
      return capture.entries
    }
  }

  /// Keeps a note that isn't added yet for the next launch. An empty one removes the file.
  func saveDraft(_ text: String, of capture: Capture) throws {
    try checkFolder(of: capture)
    let file = draftFile(in: capture.folder)
    if text.isEmpty {
      // Most notes are added without a quit in between, and then there is no file.
      if FileManager.default.fileExists(atPath: file.path) {
        try FileManager.default.removeItem(at: file)
      }
    } else {
      try Data(text.utf8).write(to: file, options: .atomic)
    }
  }

  /// Copies a file into the capture's folder. `add` then puts it in the timeline.
  func copyFile(_ file: URL, into capture: Capture) async throws -> Entry.Content {
    try checkFolder(of: capture)
    let copy = try copyWhole(file, into: subfolder(filesFolder(in: capture.folder)))
    let size = try copy.resourceValues(forKeys: [.fileSizeKey]).fileSize
    return .file(path: "files/\(copy.lastPathComponent)", size: size.map(Int64.init))
  }

  /// Copies an image into the capture's `screenshots/`. `add` then puts it in the timeline.
  func copyScreenshot(_ image: URL, into capture: Capture) throws -> Entry.Content {
    try checkFolder(of: capture)
    let copy = try copyWhole(image, into: subfolder(capture.folder.appending(path: "screenshots")))
    return .screenshot(path: "screenshots/\(copy.lastPathComponent)")
  }

  /// Undoes `copyFile` or `copyScreenshot` for a file that couldn't be put in the timeline.
  func removeCopy(_ content: Entry.Content, from capture: Capture) {
    let path: String
    switch content {
    case .file(let filePath, _), .screenshot(let filePath): path = filePath
    case .transcript, .note, .star: return
    }
    do {
      try FileManager.default.removeItem(at: capture.folder.appending(path: path))
    } catch {
      Self.logger.error("Couldn't remove a copy: \(error)")
    }
  }

  func export(_ capture: Capture, to directory: URL) async throws {
    try checkSameFolder(of: capture)
    let partial = directory.appending(path: ".\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: partial) }
    _ = try copy(capture.folder, into: directory, by: partial) {
      // A folder locked in Finder stays locked when copied, and then can't be moved. The rest stays,
      // because a shared folder gives its rules to what is put in it.
      try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: partial.path)
      // The person hasn't added this text to the capture.
      try? FileManager.default.removeItem(at: draftFile(in: partial))
    }
  }

  /// Copies outside the capture first, so a copy cut off by a quit or a crash is never in an export.
  private func copyWhole(_ source: URL, into directory: URL) throws -> URL {
    let staging = copyingFolder.appending(path: UUID().uuidString)
    do {
      try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
      let lock: FileHandle?
      do {
        lock = try FileHandle.copyingLock(on: staging)
      } catch let error as POSIXError where error.code != .EAGAIN {
        // Some drives that can hold a home folder refuse locks. A copy that is cut off there stays,
        // because nothing shows that it isn't still being made.
        lock = nil
      }
      defer {
        try? removeProtection(from: staging)
        try? FileManager.default.removeItem(at: staging)
        try? lock?.close()
      }
      let partial = staging.appending(path: source.lastPathComponent)
      return try copy(source, into: directory, by: partial) { try removeProtection(from: partial) }
    } catch CocoaError.fileWriteOutOfSpace {
      // The system's own error names the hidden folder.
      let file = directory.appending(path: source.lastPathComponent)
      throw CocoaError(.fileWriteOutOfSpace, userInfo: [NSFilePathErrorKey: file.path])
    }
  }

  /// Deletes what a quit or crash left of files that were being added. It can take seconds.
  func removeCutOffCopies() async {
    let folders =
      (try? FileManager.default.contentsOfDirectory(
        at: copyingFolder, includingPropertiesForKeys: nil)) ?? []
    for folder in folders {
      do {
        let lock = try FileHandle.copyingLock(on: folder)
        defer { try? lock.close() }
        try removeProtection(from: folder)
        try FileManager.default.removeItem(at: folder)
      } catch let error as POSIXError where error.code == .EAGAIN {
        // Another copy of Keetra is still copying into it.
        continue
      } catch {
        Self.logger.error("Couldn't remove a copy that was cut off: \(error)")
      }
    }
  }

  /// Lets the owner open, move and delete a copy. A copy keeps the lock that Finder puts on a file,
  /// the rule against deleting that macOS puts on folders such as Desktop, and a read-only mode.
  private func removeProtection(from copy: URL) throws {
    // FileManager's listings leave out files whose name starts with "._".
    let root = strdup(copy.path)
    defer { free(root) }
    guard let items = fts_open([root, nil], FTS_PHYSICAL | FTS_NOCHDIR, nil) else {
      throw lastError()
    }
    defer { fts_close(items) }
    while let item = fts_read(items) {
      let kind = Int32(item.pointee.fts_info)
      // A folder comes a second time after its contents.
      if kind == FTS_DP { continue }
      if [FTS_DNR, FTS_ERR, FTS_NS].contains(kind) {
        throw POSIXError(POSIXErrorCode(rawValue: item.pointee.fts_errno) ?? .EIO)
      }
      let path = String(cString: item.pointee.fts_path)
      // Most files need no change, and writing one anyway doubles the time to add a large folder.
      let info = item.pointee.fts_statp.pointee
      let locks = UInt32(UF_IMMUTABLE | UF_APPEND)
      if info.st_flags & locks != 0, lchflags(path, info.st_flags & ~locks) != 0 {
        throw lastError()
      }
      // A link has no rules, and the calls below would change the person's own file.
      if kind != FTS_SL && kind != FTS_SLNONE {
        try removeRules(from: path)
        // One of the removed rules can be all that let the person read the original.
        let needed = kind == FTS_D ? S_IRWXU : S_IRUSR
        if info.st_mode & needed != needed, chmod(path, info.st_mode & ~S_IFMT | needed) != 0 {
          throw lastError()
        }
      }
    }
    if errno != 0 { throw lastError() }
  }

  private func removeRules(from path: String) throws {
    if let rules = acl_get_file(path, ACL_TYPE_EXTENDED) {
      acl_free(UnsafeMutableRawPointer(rules))
    } else if errno == ENOENT {
      // The file has no rules.
      return
    }
    let noRules = acl_init(0)
    defer { acl_free(UnsafeMutableRawPointer(noRules)) }
    // Some drives that can hold a home folder have no such rules, and refuse the call.
    if acl_set_file(path, ACL_TYPE_EXTENDED, noRules) != 0, errno != ENOTSUP { throw lastError() }
  }

  private func lastError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

  /// Never overwrites: a second `plan.txt` becomes `plan 2.txt`. The copy is made at `partial`, on
  /// the same volume, and then moved, so a copy that is cut off never looks complete. `prepare` runs
  /// before the move. The caller removes `partial` when this throws.
  private func copy(
    _ source: URL, into directory: URL, by partial: URL, prepare: () throws -> Void
  ) throws -> URL {
    let fileManager = FileManager.default
    // The system's own errors for these two name the hidden copy and blame the destination.
    guard fileManager.fileExists(atPath: source.path) else {
      throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: source.path])
    }
    let linked = source.resolvingSymlinksInPath()
    let original = try URL(
      resolvingAliasFileAt: linked, options: [.withoutUI, .withoutMounting])
    guard fileManager.isReadableFile(atPath: original.path) else {
      throw CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: source.path])
    }
    try fileManager.copyItem(at: original, to: partial)
    try prepare()
    // Finder names an alias "plan.md alias", which hides the file's type.
    let name = (original.path == linked.path ? source : original).lastPathComponent as NSString
    var copy = directory.appending(path: name as String)
    var number = 1
    while true {
      do {
        try fileManager.moveItem(at: partial, to: copy)
        return copy
      } catch CocoaError.fileWriteFileExists {
        number += 1
        // NSString, because URL takes the ".07 ABCD" that ends a capture's folder name for an
        // extension.
        let suffix = name.pathExtension.isEmpty ? "" : ".\(name.pathExtension)"
        copy = directory.appending(path: "\(name.deletingPathExtension) \(number)\(suffix)")
      }
    }
  }

  private func subfolder(_ folder: URL) throws -> URL {
    do {
      // Without intermediate directories, so a capture deleted in Finder doesn't come back empty.
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    } catch CocoaError.fileWriteFileExists {}
    return folder
  }

  private func metadata(in folder: URL) throws -> Metadata {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Metadata.self, from: Data(contentsOf: metadataFile(in: folder)))
  }

  /// Throws when the folder now holds another capture, whose text a save would replace. A folder whose
  /// `capture.json` can't be read passes.
  private func checkFolder(of capture: Capture) throws {
    // The start is then the folder's date.
    if capture.damagedFiles.contains(.metadata) { return }
    if let startedAt = try? metadata(in: capture.folder).startedAt,
      // The file has whole seconds.
      abs(startedAt.timeIntervalSince(capture.startedAt)) >= 1
    {
      throw OtherCapture()
    }
  }

  /// Also throws when a `capture.json` that can't be read hides whose folder it is, and it isn't the
  /// folder that the capture had. Only for what loses nothing when it is refused: a folder restored from
  /// a backup is another one too, and a save has to go on there.
  private func checkSameFolder(of capture: Capture) throws {
    try checkFolder(of: capture)
    if capture.damagedFiles.contains(.metadata) || (try? metadata(in: capture.folder)) == nil,
      let number = capture.place?.folder, try fileNumber(of: capture.folder) != number
    {
      throw OtherCapture()
    }
  }

  /// The entries on disk, with the transcript that `capture` holds, and what it holds beside that and
  /// the disk misses. A person can restore a file from before the last notes and corrections, and the
  /// next save would drop those for good. A note that another app has edited keeps the text on disk.
  private func savedAndHeldEntries(of capture: Capture) throws -> [Entry] {
    try checkFolder(of: capture)
    var entries = try entries(in: capture.folder)
    // Read while its file was damaged, so what it holds isn't what the file had.
    if capture.damagedFiles.contains(.entries) { return entries }
    var unmatched = entries
    let changed = capture.entries.filter { entry in
      guard !entry.isTranscript, let index = unmatched.firstIndex(of: entry) else {
        return !entry.isTranscript
      }
      unmatched.remove(at: index)
      return false
    }
    // After every exact match, or an edited note could take the place of another one at its time.
    for entry in changed {
      if entry.isNote,
        let index = unmatched.firstIndex(where: { $0.isNote && $0.time == entry.time })
      {
        unmatched.remove(at: index)
      } else {
        entries.insertInTimeOrder(entry)
      }
    }
    let transcript = capture.entries.filter(\.isTranscript)
    return entries.filter(\.isTranscript) == transcript
      ? entries : entries.replacingTranscript(with: transcript)
  }

  private func entries(in folder: URL) throws(UnreadableEntries) -> [Entry] {
    let file = entriesFile(in: folder)
    guard FileManager.default.fileExists(atPath: file.path) else {
      // The first entry writes both files, so this one was removed. An empty timeline would let the
      // next save overwrite the text that is left.
      if FileManager.default.fileExists(atPath: markdownFile(in: folder).path) {
        throw UnreadableEntries(cause: CocoaError(.fileReadNoSuchFile))
      }
      return []
    }
    do {
      return try entries(from: file)
    } catch {
      throw UnreadableEntries(cause: error)
    }
  }

  private func entries(from file: URL) throws -> [Entry] {
    let entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))
    // Any tool can edit the file, and formatting an absurd time traps. 1e9 s is 31 years.
    guard entries.allSatisfy({ (0..<1e9).contains($0.time) }) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return entries
  }

  /// Saves a change that the person can make again. When that fails, `capture.md` is written from the
  /// saved entries, or it would keep a change the person was told isn't saved. Not for a recording's
  /// text: `capture.md` can then be the only file that has it.
  private func writeChange(_ entries: [Entry], to capture: Capture) throws {
    do {
      try write(entries, to: capture)
    } catch {
      var capture = capture
      capture.entries = try self.entries(in: capture.folder)
      try Data(capture.markdown().utf8)
        .write(to: markdownFile(in: capture.folder), options: .atomic)
      throw error
    }
  }

  private func write(_ entries: [Entry], to capture: Capture) throws {
    var capture = capture
    capture.entries = entries
    let data = try encode(entries)
    let file = entriesFile(in: capture.folder)
    // Or a failure between the two writes below would make the capture look damaged.
    if !FileManager.default.fileExists(atPath: file.path) {
      try encode([]).write(to: file, options: .atomic)
    }
    try Data(capture.markdown().utf8)
      .write(to: markdownFile(in: capture.folder), options: .atomic)
    // Last, because this file decides which entries exist.
    try data.write(to: file, options: .atomic)
  }

  private func encode(_ entries: [Entry]) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(entries)
  }

  private func write(_ metadata: Metadata, to folder: URL) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(metadata).write(to: metadataFile(in: folder), options: .atomic)
  }

  /// Hidden, so it isn't listed as a capture.
  private var copyingFolder: URL { root.appending(path: ".copying") }
  private func metadataFile(in folder: URL) -> URL { folder.appending(path: "capture.json") }
  private func entriesFile(in folder: URL) -> URL { folder.appending(path: "entries.json") }
  private func unfinishedTranscriptFile(in folder: URL) -> URL {
    folder.appending(path: ".transcript.json")
  }
  private func rawTranscriptFile(in folder: URL) -> URL {
    folder.appending(path: "transcript.json")
  }
  private func draftFile(in folder: URL) -> URL { folder.appending(path: ".note-draft.txt") }
  private func markdownFile(in folder: URL) -> URL { folder.appending(path: "capture.md") }
  private func filesFolder(in folder: URL) -> URL { folder.appending(path: "files") }
}

extension Entry {
  fileprivate var isNote: Bool { if case .note = content { true } else { false } }
}

extension [Entry] {
  /// After those with the same time.
  fileprivate mutating func insertInTimeOrder(_ entry: Entry) {
    insert(entry, at: firstIndex { $0.time > entry.time } ?? endIndex)
  }
}

extension FileHandle {
  /// Marks a folder as being copied into, across processes, until the handle closes. The system
  /// closes it when the process ends, so a crash never leaves a lock behind. Throws `EAGAIN` when
  /// another handle holds the lock.
  static func copyingLock(on folder: URL) throws -> FileHandle {
    let descriptor = open(folder.path, O_RDONLY | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
    if descriptor < 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  }
}
