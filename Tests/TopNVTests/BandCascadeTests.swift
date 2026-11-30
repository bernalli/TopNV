import AppKit
import XCTest
@testable import TopNV
@testable import TopNVCore

@MainActor
final class BandCascadeTests: XCTestCase {
  func testReturnUsesPreparedStationaryWindowsAndHandsBackToBand() throws {
    _ = NSApplication.shared
    let executor = BandExecutor()
    defer { executor.closeAll() }
    let steady = ExecutorPlans.display()
    let id = BarRegistryID(display: 1, part: .band)
    let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
    let window = try ExecutorPlans.window(executor.apply(.init(displays: [1: steady]))[id])
    let created = NSApp.windows.filter { !existing.contains(ObjectIdentifier($0)) }
    let strips = created.compactMap { $0 as? BandSliceWindow }.sorted { $0.frame.minX < $1.frame.minX }
    XCTAssertEqual(strips.count, 64)
    let frames = strips.map(\.frame)
    XCTAssertTrue(strips.allSatisfy {
      $0.alphaValue == 0 && $0.collectionBehavior.contains(.stationary) && $0.level == window.level
    })
    XCTAssertEqual(frames.first?.minX, window.frame.minX)
    XCTAssertEqual(frames.last?.maxX, window.frame.maxX)
    let notchStart = BandSlice.notchStart(width: window.frame.width, notchWidth: ExecutorPlans.screen.notchWidth)
    let leftFrames = Array(frames.prefix(32))
    let rightFrames = Array(frames.suffix(32))
    XCTAssertEqual(leftFrames.last?.maxX, window.frame.midX - notchStart)
    XCTAssertEqual(rightFrames.first?.minX, window.frame.midX + notchStart)
    for (left, right) in zip(leftFrames, leftFrames.dropFirst()) { XCTAssertEqual(left.maxX, right.minX) }
    for (left, right) in zip(rightFrames, rightFrames.dropFirst()) { XCTAssertEqual(left.maxX, right.minX) }
    var previous = strips.map(\.alphaValue)
    for width in [40.0, 80.0, 121.5, 200.0] {
      var returning = ExecutorPlans.display(band: ExecutorPlans.part(mask: .rect(
        CGRect(x: (200 - width) / 2, y: 0, width: width, height: 34))))
      returning.cascadesOnReturn = true
      executor.apply(.init(displays: [1: returning]))
      let alpha = strips.map(\.alphaValue)
      XCTAssertEqual(alpha, Array(alpha.reversed()))
      XCTAssertTrue(zip(previous, alpha).allSatisfy { $0 <= $1 })
      if width == 40.0 { XCTAssertTrue(alpha.allSatisfy { $0 == 0 }) }
      if width == 80.0 { XCTAssertTrue(alpha.contains { $0 > 0 && $0 < 1 }) }
      XCTAssertEqual(strips.map(\.frame), frames)
      XCTAssertEqual(window.alphaValue, 0)
      previous = alpha
    }
    XCTAssertTrue(previous.allSatisfy { $0 == 1 })
    executor.apply(.init(displays: [1: steady]))
    XCTAssertTrue(strips.allSatisfy { $0.alphaValue == 0 })
    XCTAssertEqual(window.alphaValue, 1)
    executor.apply(.init(displays: [:]))
    XCTAssertTrue(strips.allSatisfy { !$0.isVisible })
  }

  func testInterruptedReturnRestoresTheBandForAnAbsentDisplayAndHidesItInOverview() throws {
    _ = NSApplication.shared
    let executor = BandExecutor()
    defer { executor.closeAll() }
    let id = BarRegistryID(display: 1, part: .band)
    let steady = ExecutorPlans.display()
    let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
    let window = try ExecutorPlans.window(executor.apply(.init(displays: [1: steady]))[id])
    let strips = NSApp.windows.filter { !existing.contains(ObjectIdentifier($0)) }
      .compactMap { $0 as? BandSliceWindow }
    var returning = ExecutorPlans.display(band: ExecutorPlans.part(mask: .rect(
      CGRect(x: 60, y: 0, width: 80, height: 34))))
    returning.cascadesOnReturn = true
    let absent = ExecutorPlans.display(band: ExecutorPlans.part(alpha: .hold), geometry: nil)
    let overview = ExecutorPlans.display(band: ExecutorPlans.part(alpha: .value(0)), kind: .overview)
    let interruptions: [(BarDisplayPlan, CGFloat)] = [(absent, 1), (overview, 0)]

    for (interrupted, expectedAlpha) in interruptions {
      executor.apply(.init(displays: [1: returning]))
      XCTAssertEqual(window.alphaValue, 0)
      XCTAssertTrue(strips.contains { $0.alphaValue > 0 })
      executor.apply(.init(displays: [1: interrupted]))
      XCTAssertEqual(window.alphaValue, expectedAlpha)
      XCTAssertTrue(strips.allSatisfy { $0.alphaValue == 0 })
      executor.apply(.init(displays: [1: steady]))
      XCTAssertEqual(window.alphaValue, 1)
    }
  }

  func testBandAlphaWhenAReturnIsInterrupted() {
    XCTAssertEqual(BandExecutor.presentationAlpha(.value(1), returning: true, wasReturning: false), .value(0))
    XCTAssertEqual(BandExecutor.presentationAlpha(.hold, returning: false, wasReturning: true), .value(1))
    XCTAssertEqual(BandExecutor.presentationAlpha(.value(0), returning: false, wasReturning: true), .value(0))
    XCTAssertEqual(BandExecutor.presentationAlpha(.hold, returning: false, wasReturning: false), .hold)
  }

  func testReduceMotionPlanCreatesNoSliceWindowsAndClosesExistingCascade() {
    _ = NSApplication.shared
    let executor = BandExecutor()
    defer { executor.closeAll() }
    let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
    var reduced = ExecutorPlans.display()
    reduced.preparesCascade = false
    executor.apply(.init(displays: [1: reduced]))
    let initialSlices = NSApp.windows.filter { !existing.contains(ObjectIdentifier($0)) }
      .compactMap { $0 as? BandSliceWindow }
    XCTAssertTrue(initialSlices.isEmpty)

    let normal = ExecutorPlans.display()
    executor.apply(.init(displays: [1: normal]))
    let createdSlices = NSApp.windows.filter { !existing.contains(ObjectIdentifier($0)) }
      .compactMap { $0 as? BandSliceWindow }
    XCTAssertEqual(createdSlices.count, 64)

    executor.apply(.init(displays: [1: reduced]))
    XCTAssertTrue(createdSlices.allSatisfy { !$0.isVisible })
  }

  func testDisablingCascadeMidReturnWithHoldAlphaRestoresBandWindow() throws {
    _ = NSApplication.shared
    let executor = BandExecutor()
    defer { executor.closeAll() }
    let id = BarRegistryID(display: 1, part: .band)
    let steady = ExecutorPlans.display()
    let window = try ExecutorPlans.window(executor.apply(.init(displays: [1: steady]))[id])
    var returning = ExecutorPlans.display(band: ExecutorPlans.part(mask: .rect(
      CGRect(x: 60, y: 0, width: 80, height: 34))))
    returning.cascadesOnReturn = true
    executor.apply(.init(displays: [1: returning]))
    XCTAssertEqual(window.alphaValue, 0)

    var reducedAbsent = ExecutorPlans.display(band: ExecutorPlans.part(alpha: .hold), geometry: nil)
    reducedAbsent.preparesCascade = false
    executor.apply(.init(displays: [1: reducedAbsent]))
    XCTAssertEqual(window.alphaValue, 1)
  }

  func testNotchlessDisplayUsesContiguousSlicesAndRebuildsWhenNotchChanges() {
    _ = NSApplication.shared
    let executor = BandExecutor()
    defer { executor.closeAll() }
    func screen(notchWidth: CGFloat) -> BarDisplay {
      BarDisplay(id: 1, frame: ExecutorPlans.screen.frame, visibleFrame: ExecutorPlans.screen.visibleFrame,
                 safeAreaTop: 32, scale: 2, notchWidth: notchWidth, isBuiltin: true)
    }
    let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
    let notchless = ExecutorPlans.display(geometry: screen(notchWidth: 0))
    executor.apply(.init(displays: [1: notchless]))
    let initialStrips = NSApp.windows.filter { !existing.contains(ObjectIdentifier($0)) }
      .compactMap { $0 as? BandSliceWindow }.sorted { $0.frame.minX < $1.frame.minX }
    XCTAssertEqual(initialStrips.count, 64)
    let initialFrames = initialStrips.map(\.frame)
    for (left, right) in zip(initialFrames, initialFrames.dropFirst()) {
      XCTAssertEqual(left.maxX, right.minX)
    }

    // Re-applying with NaN notchWidth normalizes to notchStart == 0 and keeps the same windows.
    let nanNotch = ExecutorPlans.display(geometry: screen(notchWidth: .nan))
    executor.apply(.init(displays: [1: nanNotch]))
    let afterNaN = NSApp.windows.filter { !existing.contains(ObjectIdentifier($0)) }
      .compactMap { $0 as? BandSliceWindow }
    XCTAssertEqual(Set(afterNaN.map(ObjectIdentifier.init)), Set(initialStrips.map(ObjectIdentifier.init)))

    // Switching to a notched display replaces the cascade with notch-cleared slices.
    let notched = ExecutorPlans.display(geometry: screen(notchWidth: 60))
    executor.apply(.init(displays: [1: notched]))
    XCTAssertTrue(initialStrips.allSatisfy { !$0.isVisible })
    let rebuilt = NSApp.windows.filter { !existing.contains(ObjectIdentifier($0)) }
      .compactMap { $0 as? BandSliceWindow }
      .filter { $0.isVisible }
      .sorted { $0.frame.minX < $1.frame.minX }
    XCTAssertEqual(rebuilt.count, 64)
    let notchStart = BandSlice.notchStart(width: ExecutorPlans.frame.width, notchWidth: 60)
    XCTAssertEqual(rebuilt[31].frame.maxX, ExecutorPlans.frame.midX - notchStart)
    XCTAssertEqual(rebuilt[32].frame.minX, ExecutorPlans.frame.midX + notchStart)
  }
}
