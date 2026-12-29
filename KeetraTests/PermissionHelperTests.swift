import Foundation
import Testing

@testable import Keetra

private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

@Test(arguments: [
  // Wide enough for the panel beside the sidebar.
  (
    CGRect(x: 200, y: 200, width: 1000, height: 600),
    CGRect(x: 662, y: 208, width: 530, height: 110)
  ),
  // Narrower, as System Settings opens: the panel leaves the sidebar free.
  (
    CGRect(x: 200, y: 200, width: 745, height: 600),
    CGRect(x: 448, y: 208, width: 489, height: 110)
  ),
  // Partly below and right of the screen.
  (
    CGRect(x: 900, y: -40, width: 745, height: 600),
    CGRect(x: 951, y: 0, width: 489, height: 110)
  ),
  // Partly left of it, with only the content side showing.
  (
    CGRect(x: -700, y: 200, width: 745, height: 600),
    CGRect(x: 0, y: 208, width: 489, height: 110)
  ),
  // Without the tile.
  (
    CGRect(x: 200, y: 200, width: 1000, height: 600),
    CGRect(x: 662, y: 208, width: 530, height: 68)
  ),
])
func placesThePanelInTheLowerTrailingCorner(settings: CGRect, panel: CGRect) {
  #expect(
    PermissionHelper.panelFrame(over: settings, within: screen, height: panel.height) == panel)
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
