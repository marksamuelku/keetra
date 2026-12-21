import Foundation
import Testing

@testable import Keetra

private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
private let panel = CGSize(width: 320, height: 160)

@Test func placesThePanelRightOfSystemSettings() {
  let settings = CGRect(x: 200, y: 200, width: 700, height: 500)

  #expect(
    PermissionHelper.panelFrame(size: panel, beside: settings, within: screen)
      == CGRect(x: 924, y: 370, width: 320, height: 160))
}

@Test func placesThePanelLeftWhenTheRightHasNoRoom() {
  let settings = CGRect(x: 600, y: 200, width: 700, height: 500)

  #expect(
    PermissionHelper.panelFrame(size: panel, beside: settings, within: screen)
      == CGRect(x: 256, y: 370, width: 320, height: 160))
}

@Test func centresThePanelOverTheLowerEdgeWhenNeitherSideFits() {
  let settings = CGRect(x: 200, y: 300, width: 1000, height: 500)

  #expect(
    PermissionHelper.panelFrame(size: panel, beside: settings, within: screen)
      == CGRect(x: 540, y: 220, width: 320, height: 160))
}

@Test func keepsThePanelOnScreen() {
  let settings = CGRect(x: 100, y: -40, width: 1240, height: 600)

  #expect(
    PermissionHelper.panelFrame(size: panel, beside: settings, within: screen)
      == CGRect(x: 560, y: 0, width: 320, height: 160))
}

@Test func followsTheScreenShowingMostOfSystemSettings() {
  let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
  let side = CGRect(x: 1440, y: 0, width: 1920, height: 1080)

  // Its centre is below every screen, but its top half is on the main one.
  #expect(
    PermissionHelper.screenFrame(
      for: CGRect(x: 100, y: -400, width: 753, height: 600), among: [main, side]) == main)
  #expect(
    PermissionHelper.screenFrame(
      for: CGRect(x: 1300, y: 200, width: 753, height: 600), among: [main, side]) == side)
  #expect(
    PermissionHelper.screenFrame(
      for: CGRect(x: -900, y: 200, width: 753, height: 600), among: [main, side]) == nil)
}
