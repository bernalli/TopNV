import XCTest
@testable import TopNV
@testable import TopNVCore

@MainActor
final class EntranceClockTests: XCTestCase {
  func testEntranceClockDoesNotSnapToFinishAfterThreeHundredFiftyMsLoadStall() {
    var now = 100.0
    var cancelled = false
    let clock = EntranceClock(
      display: 1,
      now: { now },
      isReduceMotion: { false },
      installDisplayLink: { _ in { cancelled = true } })

    var frames: [Double] = []
    var finishes = 0
    let entrance = BarEntrance(origin: .returnSignal, elapsedMS: 0, durationMS: BarAnimation.calm.durationMS)
    clock.start(entrance, returnSignal: 100.0, onFrame: { frames.append($0) }, onFinish: { finishes += 1 })

    // Simulate a 350 ms stall right after start() and a surfaceEnded during the stall.
    now = 100.340
    clock.surfaceEnded(at: 100.290)
    clock.finishIfOverdue()
    XCTAssertEqual(finishes, 0, "short load spike must not kill entrance via finishIfOverdue")

    now = 100.350
    for _ in 0..<40 where finishes == 0 {
      clock.stepForTesting()
      now += 1.0 / 60.0
    }

    XCTAssertEqual(finishes, 1)
    XCTAssertTrue(cancelled)
    XCTAssertGreaterThanOrEqual(frames.filter { $0 > 0 && $0 < 410.4 }.count, 10)
  }

  func testEntranceClockRecoversWhenDisplayLinkStopsFiring() {
    var now = 200.0
    var cancelled = false
    let clock = EntranceClock(
      display: 1,
      now: { now },
      isReduceMotion: { false },
      installDisplayLink: { _ in { cancelled = true } })

    var finishes = 0
    let entrance = BarEntrance(origin: .returnSignal, elapsedMS: 0, durationMS: BarAnimation.calm.durationMS)
    clock.start(entrance, returnSignal: 200.0, onFrame: { _ in }, onFinish: { finishes += 1 })

    now = 200.600
    clock.finishIfOverdue()
    XCTAssertEqual(finishes, 0)

    now = 200.760
    clock.finishIfOverdue()
    XCTAssertEqual(finishes, 1)
    XCTAssertTrue(cancelled)
  }

  func testEntranceClockCancelsImmediatelyWhenReduceMotionTurnsOnMidFlight() {
    var now = 300.0
    var reduceMotion = false
    var cancelled = false
    let clock = EntranceClock(
      display: 1,
      now: { now },
      isReduceMotion: { reduceMotion },
      installDisplayLink: { _ in { cancelled = true } })

    var frames: [Double] = []
    var finishes = 0
    let entrance = BarEntrance(origin: .returnSignal, elapsedMS: 0, durationMS: BarAnimation.calm.durationMS)
    clock.start(entrance, returnSignal: 300.0, onFrame: { frames.append($0) }, onFinish: { finishes += 1 })

    now = 300.016
    clock.stepForTesting()
    XCTAssertEqual(frames.count, 1)
    XCTAssertEqual(finishes, 0)

    reduceMotion = true
    now = 300.032
    clock.stepForTesting()
    XCTAssertEqual(finishes, 1)
    XCTAssertTrue(cancelled)
  }

  func testEntranceClockFinishesImmediatelyWithReduceMotionOrUnavailableDisplayLink() {
    var linkInstalled = false
    let reduced = EntranceClock(
      display: 1,
      now: { 10.0 },
      isReduceMotion: { true },
      installDisplayLink: { _ in
        linkInstalled = true
        return {}
      })
    var finishes = 0
    let entrance = BarEntrance(origin: .returnSignal, elapsedMS: 0, durationMS: BarAnimation.calm.durationMS)
    reduced.start(entrance, returnSignal: 10.0, onFrame: { _ in XCTFail("no frame expected") },
                  onFinish: { finishes += 1 })
    XCTAssertEqual(finishes, 1)
    XCTAssertFalse(linkInstalled)

    let unavailable = EntranceClock(
      display: 1,
      now: { 10.0 },
      isReduceMotion: { false },
      installDisplayLink: { _ in nil })
    var unavailableFinishes = 0
    unavailable.start(entrance, returnSignal: 10.0, onFrame: { _ in XCTFail("no frame expected") },
                      onFinish: { unavailableFinishes += 1 })
    XCTAssertEqual(unavailableFinishes, 1)
  }

  func testStartingTwiceCancelsPreviousLinkAndResetsEndState() {
    var now = 400.0
    var invalidations: [Int] = []
    var nextLink = 0
    let clock = EntranceClock(
      display: 1,
      now: { now },
      isReduceMotion: { false },
      installDisplayLink: { _ in
        nextLink += 1
        let id = nextLink
        return { invalidations.append(id) }
      })

    let entrance = BarEntrance(origin: .returnSignal, elapsedMS: 0, durationMS: BarAnimation.calm.durationMS)
    var firstFinishes = 0
    clock.start(entrance, returnSignal: 400.0, onFrame: { _ in }, onFinish: { firstFinishes += 1 })
    clock.surfaceEnded(at: 400.010)

    var secondFrames: [Double] = []
    var secondFinishes = 0
    now = 400.050
    clock.start(entrance, returnSignal: 400.050, onFrame: { secondFrames.append($0) },
                onFinish: { secondFinishes += 1 })
    XCTAssertEqual(firstFinishes, 1)
    XCTAssertEqual(invalidations, [1])

    clock.surfaceEnded(at: 400.060)
    now = 400.066
    clock.stepForTesting()
    XCTAssertEqual(secondFrames.count, 1)
    XCTAssertEqual(secondFinishes, 0)

    clock.cancel()
    XCTAssertEqual(secondFinishes, 1)
    XCTAssertEqual(invalidations, [1, 2])
  }

  func testSurfaceEndedAfterOverdueDoesNotDoubleFinishAndLeavesClockReusable() {
    var now = 500.0
    var invalidations = 0
    let clock = EntranceClock(
      display: 1,
      now: { now },
      isReduceMotion: { false },
      installDisplayLink: { _ in { invalidations += 1 } })

    let entrance = BarEntrance(origin: .returnSignal, elapsedMS: 0, durationMS: BarAnimation.calm.durationMS)
    var firstFinishes = 0
    clock.start(entrance, returnSignal: 500.0, onFrame: { _ in }, onFinish: { firstFinishes += 1 })

    now = 500.800
    clock.finishIfOverdue()
    XCTAssertEqual(firstFinishes, 1)
    XCTAssertEqual(invalidations, 1)

    // Late surfaceEnded arrives after overdue completion.
    now = 500.850
    clock.surfaceEnded(at: 500.850)
    XCTAssertEqual(firstFinishes, 1)

    var secondFrames: [Double] = []
    var secondFinishes = 0
    now = 501.000
    clock.start(entrance, returnSignal: 501.000, onFrame: { secondFrames.append($0) },
                onFinish: { secondFinishes += 1 })
    now = 501.016
    clock.stepForTesting()
    XCTAssertEqual(secondFrames.count, 1)
    XCTAssertEqual(secondFinishes, 0)
    clock.cancel()
    XCTAssertEqual(secondFinishes, 1)
  }
}
