import ServiceManagement
import Testing

@testable import Keetra

struct SettingsViewTests {
  @Test(arguments: [
    (SMAppService.Status.enabled, LaunchAtLogin.awaitingApproval, false, LaunchAtLogin.on),
    (.requiresApproval, .off, true, .awaitingApproval),
    // Keetra becomes active again before the person has approved it.
    (.requiresApproval, .awaitingApproval, false, .awaitingApproval),
    // The person turned it off in Login Items.
    (.requiresApproval, .on, false, .off),
    (.notRegistered, .awaitingApproval, false, .off),
  ])
  func launchAtLoginWaitsForApprovalOnlyAfterATurnOnHere(
    status: SMAppService.Status, previous: LaunchAtLogin, turningOn: Bool, expected: LaunchAtLogin
  ) {
    #expect(LaunchAtLogin(status, after: previous, turningOn: turningOn) == expected)
  }
}
