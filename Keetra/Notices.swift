/// The notices that `CaptureModel` has to show: which one is on screen, which ones wait behind it, and
/// what dismissing removes.
struct Notices {
  typealias Problem = CaptureModel.Problem

  /// A capture whose newest text is only in memory, and what the person did with the notice about it.
  private struct UnsavedCapture {
    var id: Capture.ID
    var failure: CaptureModel.SaveFailure
    var isDismissed = false
  }

  /// The last thing that went wrong, beside a silent microphone, unsaved captures and corrections.
  var latest: Problem?
  /// Apart from `latest`, which goes when the person does something, while the microphone stays silent.
  var silentMicrophone: Problem?
  /// Newest last. A capture leaves once it is saved or gone. Until then its notice comes back after any
  /// newer one, unless the person dismissed it.
  private var unsavedCaptures: [UnsavedCapture] = []
  /// Newest last. Each goes only when the person dismisses it, because it has their text.
  private var droppedCorrections: [Problem] = []
  /// Why the open correction couldn't be saved.
  var openCorrection: Problem?
  /// Whether an open or closed correction stopped something the person asked for. The other notice then
  /// waits.
  var isCorrectionFirst = false

  /// The notice on screen. One about an open correction waits behind any other: each click outside its
  /// field tries to save it again, and would hide a notice the person hasn't read.
  var current: Problem? {
    if isOpenCorrectionShown { return openCorrection }
    if isDroppedCorrectionShown { return droppedCorrections.last }
    return newest
  }

  private var newest: Problem? {
    latest ?? silentMicrophone ?? unsavedFailure.map(Problem.cannotSave)
  }

  var hasDroppedCorrection: Bool { !droppedCorrections.isEmpty }

  private var unsavedFailure: CaptureModel.SaveFailure? {
    unsavedCaptures.last { !$0.isDismissed }?.failure
  }

  private var isOpenCorrectionShown: Bool {
    openCorrection != nil
      && (isCorrectionFirst || (newest == nil && !hasDroppedCorrection))
  }

  private var isDroppedCorrectionShown: Bool {
    hasDroppedCorrection && !isOpenCorrectionShown && (isCorrectionFirst || newest == nil)
  }

  /// Puts the notice in front of any other.
  mutating func show(_ problem: Problem) {
    latest = problem
    isCorrectionFirst = false
  }

  mutating func dismiss() {
    if isOpenCorrectionShown {
      clearOpenCorrection()
    } else if isDroppedCorrectionShown {
      droppedCorrections.removeLast()
      isCorrectionFirst = false
    } else if latest != nil {
      latest = nil
    } else if silentMicrophone != nil {
      silentMicrophone = nil
    } else if let unsavedFailure {
      // All with this failure, because the notice reads the same for each of them.
      for index in unsavedCaptures.indices where unsavedCaptures[index].failure == unsavedFailure {
        unsavedCaptures[index].isDismissed = true
      }
    }
  }

  /// Puts the notice in front of any other.
  mutating func showSilentMicrophone(input: String?) {
    silentMicrophone = .silentMicrophone(input: input)
    latest = nil
    isCorrectionFirst = false
  }

  mutating func clearOpenCorrection() {
    openCorrection = nil
    isCorrectionFirst = false
  }

  mutating func addDroppedCorrection(_ problem: Problem) {
    droppedCorrections.append(problem)
    latest = nil
  }

  mutating func forgetDroppedCorrections() { droppedCorrections = [] }

  /// Puts the notice in front of any other. Does nothing more for a capture that already has one, so
  /// one that was dismissed stays away, unless a swap of folder names is what fails now: only the notice
  /// says how to end that.
  mutating func showUnsaved(_ id: Capture.ID, _ failure: CaptureModel.SaveFailure) {
    if let index = unsavedCaptures.firstIndex(where: { $0.id == id }) {
      if failure == .otherCapture, unsavedCaptures[index].failure != failure {
        unsavedCaptures[index].isDismissed = false
      }
      unsavedCaptures[index].failure = failure
      return
    }
    unsavedCaptures.append(UnsavedCapture(id: id, failure: failure))
    latest = nil
    isCorrectionFirst = false
  }

  mutating func clearUnsaved(_ id: Capture.ID) {
    unsavedCaptures.removeAll { $0.id == id }
  }

  /// Lets a new try show the notice about swapped folder names again, or it could fail without a word.
  /// The person can only end this failure in Finder.
  mutating func forgetDismissedSwaps() {
    unsavedCaptures.removeAll { $0.isDismissed && $0.failure == .otherCapture }
  }

  /// `newIDs` has the new ID of each capture by its old one.
  mutating func follow(_ newIDs: [Capture.ID: Capture.ID]) {
    for index in unsavedCaptures.indices {
      let id = unsavedCaptures[index].id
      unsavedCaptures[index].id = newIDs[id] ?? id
    }
  }
}
