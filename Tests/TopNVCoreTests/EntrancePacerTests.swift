import XCTest
@testable import TopNVCore

final class EntrancePacerTests: XCTestCase {
  private let calmDuration = BarAnimation.calm.durationMS  // 570 ms; bar finishes expanding at 410.4 ms

  func testInitialStallBeyondReturnDurationStillPlaysVisibleExpansionFrames() throws {
    var pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: 0, startTime: 100.0, usesReturnTiming: true)
    var frames: [Double] = []
    var finished = false
    // 350 ms load stall before the first display-link tick, then 60 Hz ticks.
    var now = 100.350
    for _ in 0..<40 {
      switch pacer.tick(at: now) {
      case .wait:
        XCTFail("unexpected wait for zero initial elapsed")
      case let .frame(elapsed):
        frames.append(elapsed)
      case .finish:
        finished = true
      }
      if finished { break }
      now += 1.0 / 60.0
    }
    XCTAssertTrue(finished)
    let expandingFrames = frames.filter { $0 > 0 && $0 < 410.4 }
    XCTAssertGreaterThanOrEqual(expandingFrames.count, 10, "expected smooth expansion frames after 350 ms stall")
    let firstFrame = try XCTUnwrap(frames.first)
    XCTAssertLessThan(firstFrame, 100, "first frame after stall must start near the notch, not full width")
    for (previous, current) in zip(frames, frames.dropFirst()) {
      XCTAssertGreaterThanOrEqual(current, previous)
    }
  }

  func testSustainedHeavyLoadStillAnimatesAcrossMultipleExpansionFrames() {
    var pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: 0, startTime: 50.0, usesReturnTiming: true)
    var frames: [Double] = []
    var finished = false
    var now = 50.100
    for _ in 0..<25 {
      switch pacer.tick(at: now) {
      case .wait:
        break
      case let .frame(elapsed):
        frames.append(elapsed)
      case .finish:
        finished = true
      }
      if finished { break }
      now += 0.100  // 10 fps under sustained heavy load
    }
    XCTAssertTrue(finished)
    let expandingFrames = frames.filter { $0 > 0 && $0 < 410.4 }
    XCTAssertGreaterThanOrEqual(expandingFrames.count, 6)
    XCTAssertLessThan(now - 50.0, EntrancePacer.maxWallClockMS / 1000.0)
  }

  func testSmoothSixtyAndOneTwentyHzMatchWallClockReturnTiming() {
    for step in [1.0 / 60.0, 1.0 / 120.0] {
      var pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: 0, startTime: 10.0, usesReturnTiming: true)
      var reference = ReturnTiming()
      var now = 10.0
      var ended = false
      var finished = false
      for _ in 0..<80 {
        now += step
        let wallMS = (now - 10.0) * 1000
        if !ended && wallMS >= 280 {
          ended = true
          pacer.surfaceEnded(at: now, receivedAt: now)
          reference.surfaceEnded(at: wallMS, receivedAt: wallMS)
        }
        let expected = reference.progress(at: wallMS) * calmDuration
        switch pacer.tick(at: now) {
        case .wait:
          XCTFail("unexpected wait")
        case let .frame(elapsed):
          XCTAssertLessThan(expected, calmDuration)
          XCTAssertEqual(elapsed, expected, accuracy: 0.001)
        case let .finish(reason):
          XCTAssertGreaterThanOrEqual(expected, calmDuration - 0.001)
          XCTAssertEqual(reason, .complete)
          finished = true
        }
        if finished { break }
      }
      XCTAssertTrue(finished, "expected smooth entrance to finish at step=\(step)")
    }
  }

  func testSurfaceEndedDuringInitialStallDoesNotJumpToFinish() {
    var pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: 0, startTime: 20.0, usesReturnTiming: true)
    // System surface finishes during a 350 ms stall before tick 1 arrives.
    pacer.surfaceEnded(at: 20.290, receivedAt: 20.340)
    var frames: [Double] = []
    var finishReason: EntrancePacer.FinishReason?
    var now = 20.350
    for _ in 0..<40 {
      switch pacer.tick(at: now) {
      case .wait:
        break
      case let .frame(elapsed):
        frames.append(elapsed)
      case let .finish(reason):
        finishReason = reason
      }
      if finishReason != nil { break }
      now += 1.0 / 60.0
    }
    XCTAssertEqual(finishReason, .complete)
    XCTAssertGreaterThanOrEqual(frames.filter { $0 > 0 && $0 < 410.4 }.count, 10)
  }

  func testSettingsEntranceWithoutReturnTimingCapsStallStep() {
    var pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: 0, startTime: 0.0, usesReturnTiming: false)
    let first = pacer.tick(at: 0.600)
    guard case let .frame(elapsed) = first else {
      XCTFail("expected capped first frame, got \(first)")
      return
    }
    XCTAssertEqual(elapsed, EntrancePacer.maxFrameStepMS, accuracy: 0.001)
  }

  func testNegativeInitialElapsedWaitsUntilZero() {
    for usesReturnTiming in [false, true] {
      var pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: -50,
                                startTime: 1.0, usesReturnTiming: usesReturnTiming)
      XCTAssertEqual(pacer.tick(at: 1.016), .wait)
      XCTAssertEqual(pacer.tick(at: 1.032), .wait)
      guard case let .frame(elapsed) = pacer.tick(at: 1.060) else {
        XCTFail("expected frame once pacedMS reaches zero (usesReturnTiming=\(usesReturnTiming))")
        return
      }
      XCTAssertGreaterThanOrEqual(elapsed, 0)
    }
  }

  func testPreviewPauseUnderEightHzLoadStillPlaysVisibleMotion() {
    var pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: -600,
                              startTime: 0.0, usesReturnTiming: false)
    for tick in 1...4 {
      XCTAssertEqual(pacer.tick(at: Double(tick) * 0.125), .wait)
    }
    guard case let .frame(fifth) = pacer.tick(at: 5 * 0.125) else {
      XCTFail("expected first visible frame on fifth 8 Hz tick")
      return
    }
    XCTAssertEqual(fifth, 25.0, accuracy: 0.001)
  }

  func testOverdueIgnoresShortLoadSpikeAndRecoversFromDeadLinkOrWallCap() {
    let pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: 0, startTime: 100.0, usesReturnTiming: true)
    // 350 ms silence under load must not kill the entrance.
    XCTAssertFalse(pacer.isOverdue(at: 100.350))
    // 600 ms silence after durationMS is still below the 750 ms dead-link threshold.
    XCTAssertFalse(pacer.isOverdue(at: 100.600))
    // 750 ms of complete silence triggers overdue recovery.
    XCTAssertTrue(pacer.isOverdue(at: 100.750))

    // Even if ticks trickle in every 500 ms (never hitting 750 ms silence), the 2 s hard cap finishes it.
    var slow = EntrancePacer(durationMS: calmDuration, initialElapsedMS: 0, startTime: 0.0, usesReturnTiming: true)
    var previous = -1.0
    for time in [0.5, 1.0, 1.5] {
      guard case let .frame(elapsed) = slow.tick(at: time) else {
        XCTFail("expected frame step at \(time)s before maxWallClockMS")
        return
      }
      XCTAssertGreaterThan(elapsed, previous)
      previous = elapsed
    }
    XCTAssertFalse(slow.isOverdue(at: 1.9))
    XCTAssertTrue(slow.isOverdue(at: 2.0))
    XCTAssertEqual(slow.tick(at: 2.0), .finish(.overdue))
  }

  func testBackwardsAndNonFiniteTimestampsStaySafe() {
    var pacer = EntrancePacer(durationMS: calmDuration, initialElapsedMS: 0, startTime: 10.0, usesReturnTiming: true)
    guard case let .frame(first) = pacer.tick(at: 10.016) else {
      XCTFail("expected first frame")
      return
    }
    guard case let .frame(backwards) = pacer.tick(at: 9.0) else {
      XCTFail("expected monotonic frame on backwards clock")
      return
    }
    XCTAssertEqual(backwards, first, accuracy: 0.000_001)
    XCTAssertTrue(pacer.isOverdue(at: .nan))
    XCTAssertEqual(pacer.tick(at: .nan), .finish(.overdue))
  }
}
