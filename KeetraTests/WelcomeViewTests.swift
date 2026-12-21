import Testing

@testable import Keetra

struct WelcomeViewTests {
  @Test(arguments: [
    (isCompleted: false, hasCaptures: false, isListUnreadable: false, shows: true),
    (true, false, false, false),
    (false, true, false, false),
    (false, false, true, false),
  ])
  func showsOnlyToAPersonWhoIsNew(
    isCompleted: Bool, hasCaptures: Bool, isListUnreadable: Bool, shows: Bool
  ) {
    #expect(
      WelcomeView.shows(
        isCompleted: isCompleted, hasCaptures: hasCaptures, isListUnreadable: isListUnreadable)
        == shows)
  }
}
