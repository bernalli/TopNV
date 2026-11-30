import CoreGraphics

/// A corner of a screen, in AppKit coordinates (origin at the bottom-left, y grows upwards).
public enum ScreenCorner: String, CaseIterable, Sendable {
  case topLeft
  case topRight
  case bottomLeft
  case bottomRight
}

/// Pure geometry for the overlay windows. All inputs and outputs are in global AppKit
/// screen coordinates, so the functions can be tested without a window server.
public enum ScreenGeometry {
  /// The corner radius, in points. It is fixed: the app has no setting for it.
  public static let cornerRadius: CGFloat = 15

  /// Ratio between the square corner window side and the nominal continuous corner radius.
  /// Apple's continuous corner curve reaches straight-edge tangency at ~1.5287x the radius;
  /// 1.6x keeps an exact integer 24 pt window at 15 pt with transparent anti-clipping margin.
  public static let continuousCornerWindowFactor: CGFloat = 1.6

  /// A screen has a notch (camera housing) when the system reports a non-zero top safe-area inset.
  public static func isNotched(safeAreaTop: CGFloat) -> Bool {
    safeAreaTop > 0
  }

  /// Height of the menu-bar strip.
  ///
  /// Normally this is the gap between the top of the screen frame and the top of the visible
  /// frame. When the menu bar is auto-hidden that gap is zero, so the top safe-area inset is
  /// used instead, which still covers the notch.
  public static func menuBarHeight(
    frame: CGRect, visibleFrame: CGRect, safeAreaTop: CGFloat
  ) -> CGFloat {
    max(frame.maxY - visibleFrame.maxY, safeAreaTop, 0)
  }

  /// Square side length of a corner overlay window for a continuous corner of nominal `radius`,
  /// clamped to half of the shorter screen side so adjacent corner windows never overlap.
  public static func cornerWindowSide(for radius: CGFloat, frame: CGRect) -> CGFloat {
    guard radius.isFinite, radius > 0,
          !frame.isNull, !frame.isInfinite,
          frame.size.width.isFinite, frame.size.height.isFinite,
          frame.size.width > 0, frame.size.height > 0 else { return 0 }
    let desired = ceil(radius * continuousCornerWindowFactor)
    guard desired.isFinite else { return 0 }
    return min(desired, frame.size.width / 2, frame.size.height / 2)
  }

  /// Effective nominal radius drawn inside a corner window of side `windowSide`.
  /// Preserves `radius` whenever `windowSide` was not clamped, and scales it down proportionally
  /// on tiny screens so the continuous transition stays strictly inside the window.
  public static func effectiveCornerRadius(_ radius: CGFloat, windowSide: CGFloat) -> CGFloat {
    guard radius.isFinite, radius > 0,
          windowSide.isFinite, windowSide > 0 else { return 0 }
    return min(radius, windowSide / continuousCornerWindowFactor)
  }

  /// Virtual rounded-rectangle frame in local AppKit coordinates (y grows upwards) whose matching
  /// corner sits at the outer corner of `bounds`. The span is large enough that the other three
  /// corners stay far outside `bounds` and never distort the continuous curve.
  public static func cornerCutoutRect(for corner: ScreenCorner, in bounds: CGRect) -> CGRect {
    guard !bounds.isNull, !bounds.isInfinite,
          bounds.minX.isFinite, bounds.minY.isFinite,
          bounds.maxX.isFinite, bounds.maxY.isFinite,
          bounds.size.width > 0, bounds.size.height > 0 else { return .zero }
    let span = max(bounds.size.width, bounds.size.height) * 4
    guard span.isFinite else { return .zero }
    let rect: CGRect
    switch corner {
    case .topLeft: rect = CGRect(x: bounds.minX, y: bounds.maxY - span, width: span, height: span)
    case .topRight: rect = CGRect(x: bounds.maxX - span, y: bounds.maxY - span, width: span, height: span)
    case .bottomLeft: rect = CGRect(x: bounds.minX, y: bounds.minY, width: span, height: span)
    case .bottomRight: rect = CGRect(x: bounds.maxX - span, y: bounds.minY, width: span, height: span)
    }
    guard rect.minX.isFinite, rect.minY.isFinite, rect.maxX.isFinite, rect.maxY.isFinite else { return .zero }
    return rect
  }
}
