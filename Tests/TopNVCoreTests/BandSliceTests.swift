import XCTest
@testable import TopNVCore

final class BandSliceTests: XCTestCase {
  func testSlicesCoverOddAndEvenWidthsAndTrackTheCalmFront() {
    for width: CGFloat in [1512, 1501, 32] {
      let frame = CGRect(x: -300, y: 716, width: width, height: 33)
      let slices = BandSlice.pairs(in: frame)
      XCTAssertEqual(slices.first?.right.minX, frame.midX)
      XCTAssertEqual(slices.last?.left.minX, frame.minX)
      XCTAssertEqual(slices.last?.right.maxX, frame.maxX)
      for (inner, outer) in zip(slices, slices.dropFirst()) {
        XCTAssertEqual(inner.left.minX, outer.left.maxX)
        XCTAssertEqual(inner.right.maxX, outer.right.minX)
      }
      for slice in slices {
        XCTAssertEqual(slice.left.size, slice.right.size)
        XCTAssertEqual(slice.right.height, frame.height)
        XCTAssertEqual(slice.opacity(radius: 0), 0)
        var last = 0.0
        for tick in 0...36 {
          let elapsed = Double(tick) / 36 * BarAnimation.calm.durationMS
          let front = BarAnimation.calm.frame(at: elapsed, width: width, height: 33, notch: 140)
          let alpha = slice.opacity(radius: front.halfWidth)
          XCTAssertGreaterThanOrEqual(alpha, last)
          last = alpha
        }
        XCTAssertEqual(last, 1)
      }
    }
  }

  func testNotchedSlicesStartOutsideCameraHousingAndSoftlyFeatherAcrossTwoSlices() {
    for width: CGFloat in [1512, 1501, 200] {
      let notch: CGFloat = width > 500 ? 185 : 60
      let frame = CGRect(x: -300, y: 716, width: width, height: 33)
      let expectedStart = BandSlice.notchStart(width: width, notchWidth: notch)
      XCTAssertGreaterThan(expectedStart, 0)
      XCTAssertLessThan(expectedStart, notch / 2)

      let slices = BandSlice.pairs(in: frame, notchWidth: notch)
      XCTAssertEqual(slices.count, 32)
      XCTAssertEqual(slices.first?.right.minX, frame.midX + expectedStart)
      XCTAssertEqual(slices.first?.left.maxX, frame.midX - expectedStart)
      XCTAssertEqual(slices.last?.left.minX, frame.minX)
      XCTAssertEqual(slices.last?.right.maxX, frame.maxX)
      for (inner, outer) in zip(slices, slices.dropFirst()) {
        XCTAssertEqual(inner.left.minX, outer.left.maxX)
        XCTAssertEqual(inner.right.maxX, outer.right.minX)
      }
      for slice in slices {
        XCTAssertEqual(slice.opacity(radius: 0), 0)
        XCTAssertEqual(slice.opacity(radius: expectedStart - 1), 0)
        XCTAssertEqual(slice.opacity(radius: expectedStart), 0)
        // Verifies the feathered front reaches 1 continuously just before arrival (catches missing tail).
        XCTAssertEqual(slice.opacity(radius: width / 2 - 1e-3), 1, accuracy: 1e-2)
        XCTAssertEqual(slice.opacity(radius: width / 2), 1)
        XCTAssertEqual(slice.opacity(radius: .nan), 0)
        XCTAssertEqual(slice.opacity(radius: -.infinity), 0)
        XCTAssertEqual(slice.opacity(radius: .infinity), 1)
        var last: CGFloat = 0
        for tick in 0...36 {
          let elapsed = Double(tick) / 36 * BarAnimation.calm.durationMS
          let front = BarAnimation.calm.frame(at: elapsed, width: width, height: 33, notch: notch)
          let alpha = slice.opacity(radius: front.halfWidth)
          XCTAssertGreaterThanOrEqual(alpha, last)
          last = alpha
        }
        XCTAssertEqual(last, 1)
      }
    }

  }

  func testTwoSliceSoftFrontBlendsTwoAdjacentPairsOnA14InchDisplay() {
    // Two-slice soft front: mid-travel lights two adjacent pairs partially, with 1 inside and 0 outside.
    let frame = CGRect(x: 0, y: 0, width: 1512, height: 33)
    let slices = BandSlice.pairs(in: frame, notchWidth: 185)
    let startAtZero = BarAnimation.calm.frame(at: 0, width: 1512, height: 33, notch: 185).halfWidth
    XCTAssertLessThan(slices[0].opacity(radius: startAtZero), 0.03)
    XCTAssertTrue(slices.dropFirst().allSatisfy { $0.opacity(radius: startAtZero) == 0 })

    let midRadius = (BandSlice.notchStart(width: 1512, notchWidth: 185) + 756) / 2
    let alphas = slices.map { $0.opacity(radius: midRadius) }
    let partialIndices = alphas.indices.filter { alphas[$0] > 0 && alphas[$0] < 1 }
    XCTAssertEqual(partialIndices.count, 2)
    if partialIndices.count == 2 {
      XCTAssertEqual(partialIndices[1], partialIndices[0] + 1)
      XCTAssertGreaterThan(alphas[partialIndices[0]], alphas[partialIndices[1]])
      XCTAssertTrue(alphas[..<partialIndices[0]].allSatisfy { $0 == 1 })
      XCTAssertTrue(alphas[(partialIndices[1] + 1)...].allSatisfy { $0 == 0 })
    }
  }

  func testDegenerateFramesAndNotchesFallBackSafely() {
    let valid = CGRect(x: 0, y: 0, width: 200, height: 33)
    for badNotch: CGFloat in [0, -50, 200, 300, .nan, .infinity, -.infinity] {
      XCTAssertEqual(BandSlice.notchStart(width: 200, notchWidth: badNotch), 0)
      let slices = BandSlice.pairs(in: valid, notchWidth: badNotch)
      XCTAssertFalse(slices.isEmpty)
      XCTAssertEqual(slices.first?.right.minX, valid.midX)
      XCTAssertEqual(slices.last?.right.maxX, valid.maxX)
    }
    for badWidth: CGFloat in [0, -100, .nan, .infinity, -.infinity] {
      XCTAssertEqual(BandSlice.notchStart(width: badWidth, notchWidth: 60), 0)
    }
    let invalidFrames: [CGRect] = [
      .zero,
      .null,
      .infinite,
      CGRect(x: 0, y: 0, width: -200, height: 33),
      CGRect(x: 0, y: 0, width: 200, height: -33),
      CGRect(x: CGFloat.nan, y: 0, width: 200, height: 33),
      CGRect(x: 0, y: CGFloat.infinity, width: 200, height: 33),
      CGRect(x: 1e308, y: 0, width: 1e308, height: 33),
      CGRect(x: 0, y: 1e308, width: 200, height: 1e308),
      // Parent maxX is finite, but the outermost right slice overflows maxX to +infinity.
      CGRect(x: 8.97091007729144e307, y: 0, width: 9.006021271331717e307, height: 33)
    ]
    for frame in invalidFrames {
      XCTAssertTrue(BandSlice.pairs(in: frame, notchWidth: 60).isEmpty, "\(frame)")
    }
    // Large valid span stays finite without intermediate multiplication overflow.
    let huge = BandSlice.pairs(in: CGRect(x: 0, y: 0, width: 1e308, height: 33), notchWidth: 0)
    XCTAssertEqual(huge.count, 32)
    XCTAssertTrue(huge.allSatisfy { $0.left.minX.isFinite && $0.right.maxX.isFinite })
  }
}
