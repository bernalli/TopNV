import CoreGraphics
import XCTest

@testable import TopNVCore

final class ScreenGeometryTests: XCTestCase {
  // A 14-inch MacBook Pro in its default scaled mode, with the Dock at the bottom.
  private let notchedFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
  private let notchedVisible = CGRect(x: 0, y: 70, width: 1512, height: 879)  // maxY = 949

  // MARK: - Notch detection

  func testNotchDetection() {
    XCTAssertTrue(ScreenGeometry.isNotched(safeAreaTop: 32))
    XCTAssertFalse(ScreenGeometry.isNotched(safeAreaTop: 0))
  }

  // MARK: - Bar rect

  func testBarRectOnNotchedScreenUsesMenuBarGap() {
    let rect = BarGeometry.barRect(
      frame: notchedFrame, visibleFrame: notchedVisible, safeAreaTop: 32)
    XCTAssertEqual(rect, CGRect(x: 0, y: 949, width: 1512, height: 33))
  }

  func testBarRectIsNilOnScreenWithoutNotch() {
    let frame = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let visible = CGRect(x: 0, y: 0, width: 2560, height: 1415)
    XCTAssertNil(BarGeometry.barRect(frame: frame, visibleFrame: visible, safeAreaTop: 0))
    XCTAssertEqual(
      ScreenGeometry.menuBarHeight(frame: frame, visibleFrame: visible, safeAreaTop: 0), 25)
  }

  func testBarRectWithAutoHiddenMenuBarFallsBackToSafeAreaInset() {
    let visible = CGRect(x: 0, y: 0, width: 1512, height: 982)  // maxY == frame.maxY
    let rect = BarGeometry.barRect(frame: notchedFrame, visibleFrame: visible, safeAreaTop: 32)
    XCTAssertEqual(rect, CGRect(x: 0, y: 950, width: 1512, height: 32))
  }

  func testBarRectOnScreenWithNonZeroOrigin() {
    let frame = CGRect(x: -1728, y: 200, width: 1728, height: 1117)  // maxY = 1317
    let visible = CGRect(x: -1728, y: 200, width: 1728, height: 1079)  // maxY = 1279
    let rect = BarGeometry.barRect(frame: frame, visibleFrame: visible, safeAreaTop: 32)
    XCTAssertEqual(rect, CGRect(x: -1728, y: 1279, width: 1728, height: 38))
  }

  // MARK: - Corner rects

  func testCornerRectsRadiusZeroProducesNoWindows() {
    XCTAssertTrue(BarGeometry.cornerRects(frame: notchedFrame, radius: 0).isEmpty)
    XCTAssertTrue(BarGeometry.cornerRects(frame: notchedFrame, radius: -5).isEmpty)
    XCTAssertTrue(BarGeometry.cornerRects(frame: notchedFrame, radius: .nan).isEmpty)
    XCTAssertTrue(BarGeometry.cornerRects(frame: notchedFrame, radius: .infinity).isEmpty)
    XCTAssertTrue(BarGeometry.cornerRects(frame: notchedFrame, radius: -.infinity).isEmpty)
    for badFrame in [
      CGRect.null,
      CGRect.infinite,
      CGRect(x: 0, y: 0, width: 0, height: 100),
      CGRect(x: 0, y: 0, width: 100, height: -10),
      CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100),
      CGRect(x: 0, y: CGFloat.infinity, width: 100, height: 100),
      CGRect(x: 0, y: 0, width: CGFloat.nan, height: 100),
      CGRect(x: 0, y: 0, width: 100, height: CGFloat.infinity)
    ] {
      XCTAssertTrue(BarGeometry.cornerRects(frame: badFrame, radius: 15).isEmpty)
    }
  }

  func testCornerRectsRadiusTenUsesContinuousWindowSide() {
    let rects = BarGeometry.cornerRects(frame: notchedFrame, radius: 10)
    XCTAssertEqual(rects.count, 4)
    XCTAssertEqual(rects[.topLeft], CGRect(x: 0, y: 966, width: 16, height: 16))
    XCTAssertEqual(rects[.topRight], CGRect(x: 1496, y: 966, width: 16, height: 16))
    XCTAssertEqual(rects[.bottomLeft], CGRect(x: 0, y: 0, width: 16, height: 16))
    XCTAssertEqual(rects[.bottomRight], CGRect(x: 1496, y: 0, width: 16, height: 16))
  }

  func testCornerRectsFixedRadiusFifteenUsesTwentyFourPointWindows() {
    let rects = BarGeometry.cornerRects(frame: notchedFrame, radius: ScreenGeometry.cornerRadius)
    XCTAssertEqual(rects.count, 4)
    XCTAssertEqual(rects[.topLeft], CGRect(x: 0, y: 958, width: 24, height: 24))
    XCTAssertEqual(rects[.topRight], CGRect(x: 1488, y: 958, width: 24, height: 24))
    XCTAssertEqual(rects[.bottomLeft], CGRect(x: 0, y: 0, width: 24, height: 24))
    XCTAssertEqual(rects[.bottomRight], CGRect(x: 1488, y: 0, width: 24, height: 24))
  }

  func testTopCornersStartBelowTheBar() {
    let rects = BarGeometry.cornerRects(frame: notchedFrame, radius: 10, topInset: 37)
    XCTAssertEqual(rects.count, 4)
    XCTAssertEqual(rects[.topLeft], CGRect(x: 0, y: 929, width: 16, height: 16))
    XCTAssertEqual(rects[.topRight], CGRect(x: 1496, y: 929, width: 16, height: 16))
    XCTAssertEqual(rects[.topLeft]?.maxY, notchedFrame.maxY - 37)
    XCTAssertEqual(rects[.topRight]?.maxY, notchedFrame.maxY - 37)
  }

  func testZeroTopInsetKeepsCornersAtTheScreenEdges() {
    let rects = BarGeometry.cornerRects(frame: notchedFrame, radius: 10, topInset: 0)
    XCTAssertEqual(rects[.topLeft], CGRect(x: 0, y: 966, width: 16, height: 16))
    XCTAssertEqual(rects[.topRight], CGRect(x: 1496, y: 966, width: 16, height: 16))
  }

  func testTopInsetLeavesBottomCornersUnchanged() {
    let rects = BarGeometry.cornerRects(frame: notchedFrame, radius: 10, topInset: 37)
    XCTAssertEqual(rects[.bottomLeft], CGRect(x: 0, y: 0, width: 16, height: 16))
    XCTAssertEqual(rects[.bottomRight], CGRect(x: 1496, y: 0, width: 16, height: 16))
  }

  func testTopInsetClampsWindowSideToRemainingHeight() {
    let frame = CGRect(x: -100, y: 200, width: 100, height: 40)
    let rects = BarGeometry.cornerRects(frame: frame, radius: 30, topInset: 30)
    XCTAssertEqual(rects[.topLeft], CGRect(x: -100, y: 205, width: 5, height: 5))
    XCTAssertEqual(rects[.topRight], CGRect(x: -5, y: 205, width: 5, height: 5))
    XCTAssertEqual(rects[.bottomLeft], CGRect(x: -100, y: 200, width: 5, height: 5))
    XCTAssertEqual(rects[.bottomRight], CGRect(x: -5, y: 200, width: 5, height: 5))
  }

  func testTopInsetCoveringScreenProducesNoWindows() {
    for inset in [notchedFrame.height, notchedFrame.height + 100] {
      let rects = BarGeometry.cornerRects(frame: notchedFrame, radius: 10, topInset: inset)
      XCTAssertTrue(rects.isEmpty)
    }
  }

  func testInvalidTopInsetsAreTreatedAsZero() {
    for inset: CGFloat in [-37, .nan, .infinity, -.infinity] {
      let rects = BarGeometry.cornerRects(frame: notchedFrame, radius: 10, topInset: inset)
      XCTAssertEqual(rects[.topLeft], CGRect(x: 0, y: 966, width: 16, height: 16))
      XCTAssertEqual(rects[.topRight], CGRect(x: 1496, y: 966, width: 16, height: 16))
      XCTAssertEqual(rects[.bottomLeft], CGRect(x: 0, y: 0, width: 16, height: 16))
      XCTAssertEqual(rects[.bottomRight], CGRect(x: 1496, y: 0, width: 16, height: 16))
    }
  }

  func testCornerRectsOnScreenWithNonZeroOrigin() {
    let frame = CGRect(x: 1512, y: -98, width: 1920, height: 1080)  // maxX 3432, maxY 982
    let rects = BarGeometry.cornerRects(frame: frame, radius: 10)
    XCTAssertEqual(rects[.topLeft], CGRect(x: 1512, y: 966, width: 16, height: 16))
    XCTAssertEqual(rects[.topRight], CGRect(x: 3416, y: 966, width: 16, height: 16))
    XCTAssertEqual(rects[.bottomLeft], CGRect(x: 1512, y: -98, width: 16, height: 16))
    XCTAssertEqual(rects[.bottomRight], CGRect(x: 3416, y: -98, width: 16, height: 16))
  }

  func testWindowSideIsClampedToHalfTheShorterSide() {
    let frame = CGRect(x: 0, y: 0, width: 100, height: 40)
    XCTAssertEqual(ScreenGeometry.cornerWindowSide(for: 30, frame: frame), 20)
    XCTAssertEqual(BarGeometry.cornerRects(frame: frame, radius: 30)[.topRight]?.width, 20)
    XCTAssertEqual(ScreenGeometry.effectiveCornerRadius(30, windowSide: 20), 12.5)
  }

  func testCornerWindowSideRejectsInvalidFramesAndRadii() {
    for radius: CGFloat in [0, -1, .nan, .infinity, -.infinity, .greatestFiniteMagnitude] {
      XCTAssertEqual(ScreenGeometry.cornerWindowSide(for: radius, frame: notchedFrame), 0)
    }
    for frame in [
      CGRect.null,
      CGRect.infinite,
      CGRect(x: 0, y: 0, width: 0, height: 100),
      CGRect(x: 0, y: 0, width: 100, height: 0),
      CGRect(x: 0, y: 0, width: -100, height: 100),
      CGRect(x: 0, y: 0, width: CGFloat.nan, height: 100),
      CGRect(x: 0, y: 0, width: 100, height: CGFloat.nan),
      CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100)
    ] {
      XCTAssertEqual(ScreenGeometry.cornerWindowSide(for: 15, frame: frame), 0)
    }
  }

  func testEffectiveCornerRadiusPreservesNominalRadiusAndClampsProportionally() {
    for radius: CGFloat in [0.5, 1, 7.5, 10, 15, 20] {
      let side = ScreenGeometry.cornerWindowSide(for: radius, frame: notchedFrame)
      XCTAssertGreaterThanOrEqual(side, radius * ScreenGeometry.continuousCornerWindowFactor)
      XCTAssertEqual(ScreenGeometry.effectiveCornerRadius(radius, windowSide: side), radius)
    }
    XCTAssertEqual(ScreenGeometry.effectiveCornerRadius(15, windowSide: 10), 6.25)
    for bad: CGFloat in [0, -5, .nan, .infinity, -.infinity] {
      XCTAssertEqual(ScreenGeometry.effectiveCornerRadius(bad, windowSide: 24), 0)
      XCTAssertEqual(ScreenGeometry.effectiveCornerRadius(15, windowSide: bad), 0)
    }
  }

  // MARK: - Fixed radius

  func testCornerRadiusIsFixedAtFifteenPoints() {
    XCTAssertEqual(ScreenGeometry.cornerRadius, 15)
  }

  // MARK: - Continuous cutout rect

  func testCornerCutoutRectAnchorsEachCornerAndContainsBounds() {
    let cases = [
      CGRect(x: 0, y: 0, width: 24, height: 24),
      CGRect(x: 0, y: 0, width: 30, height: 24),
      CGRect(x: 0, y: 0, width: 24, height: 30),
      CGRect(x: 5, y: -3, width: 24, height: 24)
    ]
    for bounds in cases {
      let expectedSpan = max(bounds.width, bounds.height) * 4
      for corner in ScreenCorner.allCases {
        let rect = ScreenGeometry.cornerCutoutRect(for: corner, in: bounds)
        XCTAssertEqual(rect.width, expectedSpan)
        XCTAssertEqual(rect.height, expectedSpan)
        XCTAssertTrue(rect.contains(bounds))
        switch corner {
        case .topLeft:
          XCTAssertEqual(rect.minX, bounds.minX)
          XCTAssertEqual(rect.maxY, bounds.maxY)
        case .topRight:
          XCTAssertEqual(rect.maxX, bounds.maxX)
          XCTAssertEqual(rect.maxY, bounds.maxY)
        case .bottomLeft:
          XCTAssertEqual(rect.minX, bounds.minX)
          XCTAssertEqual(rect.minY, bounds.minY)
        case .bottomRight:
          XCTAssertEqual(rect.maxX, bounds.maxX)
          XCTAssertEqual(rect.minY, bounds.minY)
        }
      }
    }
  }

  func testCornerCutoutRectRejectsDegenerateBounds() {
    let invalid = [
      CGRect.zero,
      CGRect.null,
      CGRect.infinite,
      CGRect(x: 0, y: 0, width: -10, height: 24),
      CGRect(x: CGFloat.nan, y: 0, width: 24, height: 24),
      CGRect(x: 0, y: 0, width: 24, height: CGFloat.nan),
      CGRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: 24)
    ]
    for bounds in invalid {
      for corner in ScreenCorner.allCases {
        XCTAssertEqual(ScreenGeometry.cornerCutoutRect(for: corner, in: bounds), .zero)
      }
    }
  }
}
