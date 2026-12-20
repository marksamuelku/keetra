import Foundation
import Testing

@testable import Keetra

@Test func groupsCapturesByLocalDayNewestFirst() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Asia/Manila"))
  // 15:59 and 16:01 UTC sit on either side of midnight in Manila.
  let captures = ["2026-12-19T15:59:00Z", "2026-12-19T16:01:00Z", "2026-12-20T02:00:00Z"].map {
    Capture(folder: URL(filePath: "/\($0)"), startedAt: try! Date($0, strategy: .iso8601))
  }

  let days = CaptureDay.grouping(captures, calendar: calendar)

  #expect(
    days.map { $0.captures.map(\.id) } == [
      ["2026-12-20T02:00:00Z", "2026-12-19T16:01:00Z"], ["2026-12-19T15:59:00Z"],
    ])
}
