import CoreGraphics

/// Two stationary, mirrored windows at the same distance from the notch.
public struct BandSlice {
  public static let featherSlices: CGFloat = 2

  public let left: CGRect
  public let right: CGRect
  private let inner: CGFloat
  private let rampWidth: CGFloat
  private let origin: CGFloat
  private let end: CGFloat
  private let tail: CGFloat

  /// Inner half-width behind the hardware notch where slices do not need to be placed.
  public static func notchStart(width: CGFloat, notchWidth: CGFloat) -> CGFloat {
    CGFloat(BarAnimation.calmNotchStart(width: Double(width), notch: Double(notchWidth))).rounded(.down)
  }

  public func opacity(radius: CGFloat) -> CGFloat {
    guard radius > origin, end > origin, rampWidth > 0 else { return 0 }
    if radius >= end { return 1 }
    let progress = (radius - origin) / (end - origin)
    let front = origin + (end + tail - origin) * progress
    return min(1, max(0, (front - inner) / rampWidth))
  }

  public static func pairs(in frame: CGRect, notchWidth: CGFloat = 0) -> [BandSlice] {
    guard !frame.isNull, !frame.isInfinite,
          frame.origin.x.isFinite, frame.origin.y.isFinite,
          frame.size.width.isFinite, frame.size.height.isFinite,
          frame.size.width > 0, frame.size.height > 0,
          frame.midX.isFinite, frame.maxX.isFinite, frame.maxY.isFinite else { return [] }
    // 32 pairs give roughly one width step per refresh over a 292 ms return at 120 Hz.
    let count = 32
    let radius = frame.size.width / 2
    let origin = notchStart(width: frame.size.width, notchWidth: notchWidth)
    let span = radius - origin
    let step = span / CGFloat(count)
    var inner = origin
    var bounds: [(CGFloat, CGFloat)] = []
    var maxRampEnd = radius
    for index in 1...count {
      let outer = index == count ? radius : min(radius, origin + (step * CGFloat(index)).rounded())
      guard outer > inner else { continue }
      maxRampEnd = max(maxRampEnd, inner + (outer - inner) * featherSlices)
      bounds.append((inner, outer))
      inner = outer
    }
    guard maxRampEnd.isFinite else { return [] }
    let tail = maxRampEnd - radius
    var slices: [BandSlice] = []
    slices.reserveCapacity(bounds.count)
    for (sliceInner, sliceOuter) in bounds {
      let width = sliceOuter - sliceInner
      let right = CGRect(x: frame.midX + sliceInner, y: frame.minY, width: width, height: frame.size.height)
      let left = CGRect(x: frame.midX - sliceOuter, y: frame.minY, width: width, height: frame.size.height)
      guard !right.isInfinite, !left.isInfinite,
            right.minX.isFinite, right.maxX.isFinite,
            left.minX.isFinite, left.maxX.isFinite else { return [] }
      slices.append(BandSlice(left: left, right: right, inner: sliceInner,
                              rampWidth: width * featherSlices, origin: origin, end: radius, tail: tail))
    }
    return slices
  }
}
