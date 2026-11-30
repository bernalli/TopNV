import AppKit
import QuartzCore
import XCTest
@testable import TopNV
@testable import TopNVCore

private struct CornerTestBitmap {
  let width: Int
  let height: Int
  let rgba: [UInt8]

  func alpha(rowFromTop: Int, col: Int) -> UInt8 {
    rgba[(rowFromTop * width + col) * 4 + 3]
  }

  func assertPureBlackRGB(file: StaticString = #filePath, line: UInt = #line) {
    for pixel in 0..<(width * height) {
      let base = pixel * 4
      XCTAssertEqual(rgba[base], 0, "non-zero red at pixel \(pixel)", file: file, line: line)
      XCTAssertEqual(rgba[base + 1], 0, "non-zero green at pixel \(pixel)", file: file, line: line)
      XCTAssertEqual(rgba[base + 2], 0, "non-zero blue at pixel \(pixel)", file: file, line: line)
    }
  }

  func assertTransparentFarEdges(
    for corner: ScreenCorner, file: StaticString = #filePath, line: UInt = #line
  ) {
    let farRow = (corner == .topLeft || corner == .topRight) ? height - 1 : 0
    let farCol = (corner == .topLeft || corner == .bottomLeft) ? width - 1 : 0
    for col in 0..<width {
      XCTAssertEqual(
        alpha(rowFromTop: farRow, col: col), 0,
        "non-zero alpha on far horizontal edge (\(farRow), \(col)) for \(corner)",
        file: file, line: line)
    }
    for row in 0..<height {
      XCTAssertEqual(
        alpha(rowFromTop: row, col: farCol), 0,
        "non-zero alpha on far vertical edge (\(row), \(farCol)) for \(corner)",
        file: file, line: line)
    }
  }
}

@MainActor
final class CornerViewTests: XCTestCase {
  private func makeContext(width: Int, height: Int) throws -> CGContext {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: colorSpace, bitmapInfo: bitmapInfo)
    let unwrapped = try XCTUnwrap(context)
    unwrapped.clear(CGRect(x: 0, y: 0, width: width, height: height))
    return unwrapped
  }

  private func readBitmap(_ context: CGContext) throws -> CornerTestBitmap {
    let width = context.width
    let height = context.height
    let data = try XCTUnwrap(context.data)
    let buffer = UnsafeBufferPointer(
      start: data.bindMemory(to: UInt8.self, capacity: width * height * 4),
      count: width * height * 4)
    return CornerTestBitmap(width: width, height: height, rgba: Array(buffer))
  }

  private func renderView(
    corner: ScreenCorner, radius: CGFloat = ScreenGeometry.cornerRadius,
    bounds: CGRect, scale: Int
  ) throws -> CornerTestBitmap {
    let width = Int(bounds.width) * scale
    let height = Int(bounds.height) * scale
    let context = try makeContext(width: width, height: height)
    context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    context.translateBy(x: -bounds.minX, y: -bounds.minY)
    let view = CornerView(corner: corner, radius: radius)
    view.draw(in: context, bounds: bounds)
    return try readBitmap(context)
  }

  private func renderContinuousLayerReference(
    corner: ScreenCorner, radius: CGFloat, bounds: CGRect, scale: Int
  ) throws -> [UInt8] {
    let width = Int(bounds.width) * scale
    let height = Int(bounds.height) * scale
    let context = try makeContext(width: width, height: height)
    context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    context.translateBy(x: -bounds.minX, y: -bounds.minY)
    context.clip(to: bounds)

    let cutoutRect = ScreenGeometry.cornerCutoutRect(for: corner, in: bounds)
    let layer = CALayer()
    layer.contentsScale = CGFloat(scale)
    layer.frame = CGRect(origin: .zero, size: cutoutRect.size)
    layer.backgroundColor = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
    layer.cornerRadius = radius
    layer.cornerCurve = .continuous

    context.saveGState()
    context.translateBy(x: cutoutRect.minX, y: cutoutRect.minY)
    layer.render(in: context)
    context.restoreGState()

    let bitmap = try readBitmap(context)
    return (0..<(width * height)).map { 255 - bitmap.rgba[$0 * 4 + 3] }
  }

  func testAllCornersRenderPureBlackContinuousCurveWithoutClippingAcrossScales() throws {
    let bounds = CGRect(x: 0, y: 0, width: 24, height: 24)
    for scale in [1, 2, 3] {
      var bitmaps: [ScreenCorner: CornerTestBitmap] = [:]
      for corner in ScreenCorner.allCases {
        let bitmap = try renderView(corner: corner, radius: 15, bounds: bounds, scale: scale)
        bitmap.assertPureBlackRGB()
        bitmap.assertTransparentFarEdges(for: corner)
        bitmaps[corner] = bitmap

        let last = bitmap.width - 1
        switch corner {
        case .topLeft:
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 255)
          XCTAssertEqual(bitmap.alpha(rowFromTop: last, col: last), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: last), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: last, col: 0), 0)
        case .topRight:
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: last), 255)
          XCTAssertEqual(bitmap.alpha(rowFromTop: last, col: 0), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: last, col: last), 0)
        case .bottomLeft:
          XCTAssertEqual(bitmap.alpha(rowFromTop: last, col: 0), 255)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: last), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: last, col: last), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 0)
        case .bottomRight:
          XCTAssertEqual(bitmap.alpha(rowFromTop: last, col: last), 255)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: last, col: 0), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: last), 0)
        }
      }

      // 4-way mirror symmetry across all corners.
      let topLeft = try XCTUnwrap(bitmaps[.topLeft])
      let topRight = try XCTUnwrap(bitmaps[.topRight])
      let bottomLeft = try XCTUnwrap(bitmaps[.bottomLeft])
      let bottomRight = try XCTUnwrap(bitmaps[.bottomRight])
      let size = topLeft.width
      for row in 0..<size {
        for col in 0..<size {
          let expected = Int(topLeft.alpha(rowFromTop: row, col: col))
          XCTAssertLessThanOrEqual(abs(Int(topRight.alpha(rowFromTop: row, col: size - 1 - col)) - expected), 2)
          XCTAssertLessThanOrEqual(abs(Int(bottomLeft.alpha(rowFromTop: size - 1 - row, col: col)) - expected), 2)
          XCTAssertLessThanOrEqual(
            abs(Int(bottomRight.alpha(rowFromTop: size - 1 - row, col: size - 1 - col)) - expected), 2)
        }
      }
    }
  }

  func testContinuousCurveExtendsBeyondCircularRadiusAndMatchesCALayerContinuous() throws {
    let bounds = CGRect(x: 0, y: 0, width: 24, height: 24)
    let scale = 2
    for corner in ScreenCorner.allCases {
      let bitmap = try renderView(corner: corner, radius: 15, bounds: bounds, scale: scale)
      let reference = try renderContinuousLayerReference(corner: corner, radius: 15, bounds: bounds, scale: scale)
      var maxDiff = 0
      for index in 0..<reference.count {
        let actual = Int(bitmap.rgba[index * 4 + 3])
        maxDiff = max(maxDiff, abs(actual - Int(reference[index])))
      }
      XCTAssertLessThanOrEqual(maxDiff, 2, "corner \(corner) diverged from CALayer(.continuous) by \(maxDiff)")
    }

    // Discriminant vs a 15-pt quarter circle: a continuous curve bends smoothly past 15 pt along the edges.
    let topLeft = try renderView(corner: .topLeft, radius: 15, bounds: bounds, scale: scale)
    let beyondFifteenEdgePixels = (30..<44).filter { topLeft.alpha(rowFromTop: 0, col: $0) > 0 }
    XCTAssertFalse(beyondFifteenEdgePixels.isEmpty, "expected continuous transition pixels past 15 pt")
  }

  func testClampedWindowScalesRadiusWithoutClipping() throws {
    let bounds = CGRect(x: 0, y: 0, width: 10, height: 10)
    for scale in [1, 2, 3] {
      let bitmap = try renderView(corner: .topLeft, radius: 15, bounds: bounds, scale: scale)
      bitmap.assertPureBlackRGB()
      bitmap.assertTransparentFarEdges(for: .topLeft)
      XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 255)
    }

    let bitmap = try renderView(corner: .topLeft, radius: 15, bounds: bounds, scale: 2)
    let reference = try renderContinuousLayerReference(corner: .topLeft, radius: 6.25, bounds: bounds, scale: 2)
    var maxDiff = 0
    for index in 0..<reference.count {
      maxDiff = max(maxDiff, abs(Int(bitmap.rgba[index * 4 + 3]) - Int(reference[index])))
    }
    XCTAssertLessThanOrEqual(maxDiff, 2, "clamped corner diverged from 6.25-pt CALayer(.continuous) by \(maxDiff)")
  }

  func testNonSquareAndOffsetBoundsDoNotPaintStrayStrips() throws {
    for bounds in [
      CGRect(x: 0, y: 0, width: 30, height: 24),
      CGRect(x: 0, y: 0, width: 24, height: 30),
      CGRect(x: 4, y: -2, width: 24, height: 24)
    ] {
      for corner in ScreenCorner.allCases {
        let bitmap = try renderView(corner: corner, radius: 15, bounds: bounds, scale: 2)
        bitmap.assertPureBlackRGB()
        bitmap.assertTransparentFarEdges(for: corner)
        let lastRow = bitmap.height - 1
        let lastCol = bitmap.width - 1
        switch corner {
        case .topLeft:
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 255)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: lastCol), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: lastRow, col: 0), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: lastRow, col: lastCol), 0)
        case .topRight:
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: lastCol), 255)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: lastRow, col: lastCol), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: lastRow, col: 0), 0)
        case .bottomLeft:
          XCTAssertEqual(bitmap.alpha(rowFromTop: lastRow, col: 0), 255)
          XCTAssertEqual(bitmap.alpha(rowFromTop: lastRow, col: lastCol), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: lastCol), 0)
        case .bottomRight:
          XCTAssertEqual(bitmap.alpha(rowFromTop: lastRow, col: lastCol), 255)
          XCTAssertEqual(bitmap.alpha(rowFromTop: lastRow, col: 0), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: lastCol), 0)
          XCTAssertEqual(bitmap.alpha(rowFromTop: 0, col: 0), 0)
        }
      }
    }
  }

  func testDegenerateBoundsDrawNothing() throws {
    let view = CornerView(corner: .topLeft, radius: 15)
    for invalid in [
      CGRect.zero,
      CGRect.null,
      CGRect.infinite,
      CGRect(x: 0, y: 0, width: CGFloat.nan, height: 24),
      CGRect(x: 0, y: 0, width: 24, height: CGFloat.nan),
      CGRect(x: 0, y: 0, width: -10, height: 24)
    ] {
      let context = try makeContext(width: 24, height: 24)
      view.draw(in: context, bounds: invalid)
      let bitmap = try readBitmap(context)
      XCTAssertTrue(bitmap.rgba.allSatisfy { $0 == 0 })
    }

    let validBounds = CGRect(x: 0, y: 0, width: 24, height: 24)
    for badRadius: CGFloat in [0, -5, .nan, .infinity, -.infinity] {
      let context = try makeContext(width: 24, height: 24)
      CornerView(corner: .topLeft, radius: badRadius).draw(in: context, bounds: validBounds)
      let bitmap = try readBitmap(context)
      XCTAssertTrue(bitmap.rgba.allSatisfy { $0 == 0 })
    }
  }

  func testCornerWindowAppKitDrawUsesFullBoundsEvenForPartialDirtyRect() throws {
    _ = NSApplication.shared
    let frame = CGRect(x: 0, y: 0, width: 24, height: 24)
    let window = CornerWindow(corner: .topLeft, frame: frame)
    defer { window.close() }
    let view = try XCTUnwrap(window.contentView)
    XCTAssertEqual(view.bounds, frame)

    let scale = 2
    let fullContext = try makeContext(width: 48, height: 48)
    fullContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let previous = NSGraphicsContext.current
    defer { NSGraphicsContext.current = previous }

    NSGraphicsContext.current = NSGraphicsContext(cgContext: fullContext, flipped: false)
    view.draw(view.bounds)
    let fullBitmap = try readBitmap(fullContext)
    fullBitmap.assertPureBlackRGB()
    XCTAssertEqual(fullBitmap.alpha(rowFromTop: 0, col: 0), 255)
    XCTAssertEqual(fullBitmap.alpha(rowFromTop: 47, col: 47), 0)

    // Partial dirtyRect near the curved outer edge must match the full draw in that region.
    let partialRect = CGRect(x: 10, y: 16, width: 12, height: 8)
    let partialContext = try makeContext(width: 48, height: 48)
    partialContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    partialContext.clip(to: partialRect)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: partialContext, flipped: false)
    view.draw(partialRect)
    let partialBitmap = try readBitmap(partialContext)
    partialBitmap.assertPureBlackRGB()

    for row in 0..<16 {
      for col in 20..<44 {
        XCTAssertEqual(
          partialBitmap.alpha(rowFromTop: row, col: col),
          fullBitmap.alpha(rowFromTop: row, col: col),
          "mismatch at row=\(row) col=\(col)")
      }
    }
  }
}
