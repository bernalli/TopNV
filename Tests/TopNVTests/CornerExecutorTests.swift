import AppKit
import XCTest
@testable import TopNV
@testable import TopNVCore

@MainActor
final class CornerExecutorTests: XCTestCase {
  private func parts(alpha: Double) -> [ScreenCorner: BarPartPlan] {
    let frames = BarGeometry.cornerRects(frame: ExecutorPlans.screen.frame, radius: 15, topInset: 34)
    return frames.mapValues { ExecutorPlans.part($0, alpha: .value(alpha)) }
  }

  func testCornersTakeFrameAndAlphaFromThePlan() throws {
    _ = NSApplication.shared
    let executor = CornerExecutor()
    defer { executor.closeAll() }
    let corners = parts(alpha: 0.25)
    let entries = executor.apply(BarPlan(displays: [1: ExecutorPlans.display(corners: corners)]))
    XCTAssertEqual(entries.count, 4)
    for (corner, part) in corners {
      let entry = entries[BarRegistryID(display: 1, part: .corner(corner))]
      let window = try ExecutorPlans.window(entry)
      XCTAssertEqual(window.frame, part.frame)
      XCTAssertEqual(window.alphaValue, 0.25)
      XCTAssertEqual(entry?.level, OverlayLevel.corner.rawValue)
      XCTAssertEqual(entry?.pixels, part.pixels)
    }
  }

  func testCornersOfAClosedDisplayCloseAndAHeldDisplayKeepsThem() throws {
    _ = NSApplication.shared
    let executor = CornerExecutor()
    defer { executor.closeAll() }
    let corners = parts(alpha: 0.25)
    let display = ExecutorPlans.display(corners: corners)
    let initial = executor.apply(BarPlan(displays: [1: display, 2: display]))
    let windows = try initial.mapValues { try ExecutorPlans.window($0) }
    let held = corners.mapValues { _ in ExecutorPlans.part(nil, alpha: .value(1)) }
    let remaining = executor.apply(BarPlan(displays: [1: ExecutorPlans.display(corners: held, geometry: nil)]))
    XCTAssertEqual(remaining.count, 4)
    for (id, window) in windows {
      if id.display == 1, case let .corner(corner) = id.part {
        XCTAssertEqual(remaining[id]?.window, initial[id]?.window)
        XCTAssertEqual(window.frame, corners[corner]?.frame)
        XCTAssertEqual(window.alphaValue, 1)
      } else {
        XCTAssertNil(remaining[id])
        XCTAssertFalse(window.isVisible)
      }
    }
  }

  func testCornerExecutorReusesWindowsAcrossMoveAndResize() throws {
    _ = NSApplication.shared
    let executor = CornerExecutor()
    defer { executor.closeAll() }
    let initial = executor.apply(BarPlan(displays: [1: ExecutorPlans.display(corners: parts(alpha: 1))]))
    let initialWindows = try initial.mapValues { try ExecutorPlans.window($0) }

    let movedFrames = BarGeometry.cornerRects(frame: ExecutorPlans.screen.frame, radius: 15, topInset: 38)
    let movedParts = movedFrames.mapValues { ExecutorPlans.part($0, alpha: .value(1)) }
    let moved = executor.apply(BarPlan(displays: [1: ExecutorPlans.display(corners: movedParts)]))
    for (corner, part) in movedParts {
      let id = BarRegistryID(display: 1, part: .corner(corner))
      let window = try ExecutorPlans.window(moved[id])
      XCTAssertEqual(moved[id]?.window, initial[id]?.window)
      XCTAssertTrue(window === initialWindows[id])
      XCTAssertEqual(window.frame, part.frame)
    }

    let smallFrame = CGRect(x: 100, y: -66, width: 40, height: 60)
    let resizedFrames = BarGeometry.cornerRects(frame: smallFrame, radius: 15, topInset: 36)
    let resizedParts = resizedFrames.mapValues { ExecutorPlans.part($0, alpha: .value(1)) }
    let resized = executor.apply(BarPlan(displays: [1: ExecutorPlans.display(corners: resizedParts)]))
    for (corner, part) in resizedParts {
      let id = BarRegistryID(display: 1, part: .corner(corner))
      let window = try ExecutorPlans.window(resized[id])
      XCTAssertEqual(resized[id]?.window, initial[id]?.window)
      XCTAssertTrue(window === initialWindows[id])
      XCTAssertEqual(window.frame, part.frame)
      XCTAssertEqual(window.frame.size, CGSize(width: 12, height: 12))
      XCTAssertEqual(window.contentView?.bounds, CGRect(x: 0, y: 0, width: 12, height: 12))
    }

    let restoredParts = parts(alpha: 1)
    let restored = executor.apply(BarPlan(displays: [1: ExecutorPlans.display(corners: restoredParts)]))
    for (corner, part) in restoredParts {
      let id = BarRegistryID(display: 1, part: .corner(corner))
      let window = try ExecutorPlans.window(restored[id])
      XCTAssertTrue(window === initialWindows[id])
      XCTAssertEqual(window.frame, part.frame)
      XCTAssertEqual(window.contentView?.bounds, CGRect(x: 0, y: 0, width: 24, height: 24))
    }
  }

  func testCornerViewInvalidatesDisplayOnlyWhenSizeChanges() throws {
    final class SpyCornerView: CornerView {
      var invalidations = 0
      override var needsDisplay: Bool {
        didSet { if needsDisplay { invalidations += 1 } }
      }
    }

    _ = NSApplication.shared
    let window = CornerWindow(corner: .topLeft, frame: CGRect(x: 0, y: 0, width: 24, height: 24))
    defer { window.close() }
    let productionView = try XCTUnwrap(window.contentView as? CornerView)
    XCTAssertEqual(productionView.layerContentsRedrawPolicy, .onSetNeedsDisplay)

    let spy = SpyCornerView(corner: .topLeft)
    window.contentView = spy
    spy.invalidations = 0

    window.setFrame(CGRect(x: 40, y: 80, width: 24, height: 24), display: false)
    XCTAssertEqual(spy.invalidations, 0)

    window.setFrame(CGRect(x: 40, y: 80, width: 12, height: 12), display: false)
    XCTAssertEqual(spy.invalidations, 1)
    XCTAssertEqual(spy.bounds, CGRect(x: 0, y: 0, width: 12, height: 12))

    window.setFrame(CGRect(x: 0, y: 0, width: 24, height: 24), display: false)
    XCTAssertEqual(spy.invalidations, 2)
    XCTAssertEqual(spy.bounds, CGRect(x: 0, y: 0, width: 24, height: 24))
  }
}
