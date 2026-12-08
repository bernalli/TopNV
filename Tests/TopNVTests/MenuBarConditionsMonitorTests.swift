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
    let probeWindow = try XCTUnwrap(Set(NSApp.windows).subtracting(before).first)
    XCTAssertEqual(probeWindow.frame.width, 0, accuracy: 0.001)
    XCTAssertEqual(probeWindow, monitor.probe?.button?.window)

    if let screen = probeWindow.screen, probeWindow.frame.height > 0 {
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
