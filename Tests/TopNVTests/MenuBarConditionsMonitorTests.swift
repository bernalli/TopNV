import AppKit
import TopNVCore
import XCTest
@testable import TopNV

@MainActor
final class MenuBarConditionsMonitorTests: XCTestCase {
  private func pump(_ seconds: TimeInterval = 0.25) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
  }

  /// A hidden-icon probe must not occupy horizontal space in the menu bar while still reporting
  /// the live menu bar appearance once placed on screen.
  func testProbeOccupiesZeroWidthInTheMenuBar() throws {
    _ = NSApplication.shared
    let before = Set(NSApp.windows)
    let monitor = MenuBarConditionsMonitor()
    defer { monitor.stop() }

    pump()
    let probeWindow = try XCTUnwrap(monitor.probe?.button?.window)
    XCTAssertTrue(Set(NSApp.windows).subtracting(before).contains(probeWindow))
    XCTAssertEqual(probeWindow.frame.width, 0, accuracy: 0.001)

    // `probeWindow.screen` may be nil for a window without area; match the display by position.
    // On headless CI without an active menu bar, the probe window stays off-screen (e.g. y < 0).
    if probeWindow.frame.height > 0,
       let screen = NSScreen.screens.first(where: {
         MenuBarConditionsMonitor.position(of: probeWindow.frame, isOn: $0.frame)
       }) {
      XCTAssertNotEqual(monitor.appearance(on: screen), .unknown)
      let reference = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      reference.isVisible = true
      defer { NSStatusBar.system.removeStatusItem(reference) }
      pump()
      if let refButton = reference.button, refButton.window?.screen == screen,
         (refButton.window?.frame.height ?? 0) > 0 {
        XCTAssertEqual(
          monitor.appearance(on: screen),
          MenuBarConditionsMonitor.appearance(of: refButton.effectiveAppearance))
      }
    }
  }

  /// If AppKit restores external padding on the probe window, the resize guard collapses it back.
  func testProbeReclampsWidthIfSystemRestoresPadding() throws {
    _ = NSApplication.shared
    let monitor = MenuBarConditionsMonitor()
    defer { monitor.stop() }
    let window = try XCTUnwrap(monitor.probe?.button?.window)
    pump()
    XCTAssertEqual(window.frame.width, 0, accuracy: 0.001)

    let setter = NSSelectorFromString("setExternalItemContentPadding:")
    guard window.responds(to: setter) else { return }
    window.setValue(16.0, forKey: "externalItemContentPadding")
    pump()
    XCTAssertEqual(window.frame.width, 0, accuracy: 0.001)
  }

  /// When TopNV's own menu bar icon is visible, no second status item is created; hiding it
  /// switches to a collapsed zero-width probe and showing it again removes the probe.
  func testMonitorReusesVisibleStatusItemAndSwitchesToCollapsedProbeWhenHidden() throws {
    _ = NSApplication.shared
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem.isVisible = true
    defer { NSStatusBar.system.removeStatusItem(statusItem) }

    let before = Set(NSApp.windows)
    let monitor = MenuBarConditionsMonitor(statusItem: statusItem)
    defer { monitor.stop() }

    XCTAssertNil(monitor.probe)
    XCTAssertTrue(monitor.observedButton === statusItem.button)
    XCTAssertTrue(Set(NSApp.windows).subtracting(before).isEmpty)

    var changes = 0
    monitor.onChange = { changes += 1 }

    statusItem.isVisible = false
    let probe = try XCTUnwrap(monitor.probe)
    XCTAssertTrue(monitor.observedButton === probe.button)
    XCTAssertGreaterThanOrEqual(changes, 1)
    pump()
    let probeWindow = try XCTUnwrap(probe.button?.window)
    XCTAssertEqual(probeWindow.frame.width, 0, accuracy: 0.001)

    let changesBeforeShow = changes
    statusItem.isVisible = true
    XCTAssertNil(monitor.probe)
    XCTAssertTrue(monitor.observedButton === statusItem.button)
    XCTAssertGreaterThan(changes, changesBeforeShow)

    monitor.stop()
    XCTAssertNil(monitor.probe)
    XCTAssertNil(monitor.observedButton)
    XCTAssertTrue(statusItem.isVisible)
  }

  /// The zero-width probe belongs to exactly one display, also on the shared edge of two displays
  /// placed side by side or stacked.
  func testZeroWidthProbeIsMatchedToOneDisplayByPosition() {
    let main = NSRect(x: 0, y: 0, width: 1920, height: 1080)
    let right = NSRect(x: 1920, y: 0, width: 1440, height: 900)
    let above = NSRect(x: 0, y: 1080, width: 1920, height: 1080)
    let onMain = NSRect(x: 1000, y: 1056, width: 0, height: 24)
    let onEdge = NSRect(x: 1920, y: 876, width: 0, height: 24)
    let onAbove = NSRect(x: 100, y: 2136, width: 0, height: 24)
    let offScreen = NSRect(x: 5000, y: 1056, width: 0, height: 24)

    XCTAssertEqual([main, right, above].map { MenuBarConditionsMonitor.position(of: onMain, isOn: $0) },
                   [true, false, false])
    XCTAssertEqual([main, right, above].map { MenuBarConditionsMonitor.position(of: onEdge, isOn: $0) },
                   [false, true, false])
    XCTAssertEqual([main, right, above].map { MenuBarConditionsMonitor.position(of: onAbove, isOn: $0) },
                   [false, false, true])
    XCTAssertFalse([main, right, above].contains { MenuBarConditionsMonitor.position(of: offScreen, isOn: $0) })
  }

  /// A zero-width window positioned on a display must resolve its appearance even when
  /// `NSWindow.screen` is nil, while off-screen or non-zero-width nil-screen windows stay unknown.
  func testZeroWidthWindowWithNilScreenResolvesAppearanceByPosition() throws {
    _ = NSApplication.shared
    let screen = try XCTUnwrap(NSScreen.screens.first)
    let window = ScreenlessWindow(
      contentRect: NSRect(x: screen.frame.midX, y: screen.frame.maxY - 24, width: 0, height: 24),
      styleMask: .borderless,
      backing: .buffered,
      defer: false)
    window.minSize = .zero
    window.setFrame(NSRect(x: screen.frame.midX, y: screen.frame.maxY - 24, width: 0, height: 24), display: false)
    let button = NSButton()
    button.appearance = NSAppearance(named: .darkAqua)
    window.contentView = button

    XCTAssertNil(window.screen)
    XCTAssertEqual(window.frame.width, 0, accuracy: 0.001)
    XCTAssertGreaterThan(window.frame.height, 0)
    XCTAssertEqual(MenuBarConditionsMonitor.appearance(of: button, on: screen), .dark)

    window.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.minY - 33, width: 0, height: 33), display: false)
    XCTAssertEqual(MenuBarConditionsMonitor.appearance(of: button, on: screen), .unknown)

    window.setFrame(NSRect(x: screen.frame.midX, y: screen.frame.maxY - 24, width: 16, height: 24), display: false)
    XCTAssertEqual(MenuBarConditionsMonitor.appearance(of: button, on: screen), .unknown)
  }

  /// An off-menubar status item window (height 0) must not report a spurious appearance.
  func testUnplacedStatusItemReportsUnknownAppearance() throws {
    _ = NSApplication.shared
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem.isVisible = true
    defer { NSStatusBar.system.removeStatusItem(statusItem) }

    let monitor = MenuBarConditionsMonitor(statusItem: statusItem)
    defer { monitor.stop() }

    let window = try XCTUnwrap(statusItem.button?.window)
    if window.frame.height == 0, let screen = window.screen ?? NSScreen.main {
      XCTAssertEqual(monitor.appearance(on: screen), .unknown)
    }
  }
}

private final class ScreenlessWindow: NSWindow {
  override var screen: NSScreen? { nil }
}
