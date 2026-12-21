import Testing

@testable import Keetra

struct CaptureDetailTests {
  @Test func aScreenshotKeepsItsRowWhenTextArrivesAboveIt() {
    let text = Entry(time: 1, content: .transcript(text: "Hello."))
    let one = Entry(time: 2, content: .screenshot(path: "screenshots/one.png"))
    let two = Entry(time: 3, content: .screenshot(path: "screenshots/two.png"))

    let before = TimelineItem.items(of: [one, two]).map(\.id)
    let after = TimelineItem.items(of: [text, one, two]).map(\.id)

    #expect(Array(after.dropFirst()) == before)
    #expect(Set(after).count == 3)
  }
}
