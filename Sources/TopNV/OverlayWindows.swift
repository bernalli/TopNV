import AppKit
import SwiftUI
import TopNVCore

enum OverlayLevel {
  /// Right above the wallpaper and below every other window, so the system menu bar draws
  /// on top of the black bar and stays readable and clickable.
  static let bar = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
  /// Above the Dock and normal windows, below pop-up menus so menu-bar dropdowns stay uncovered.
  static let corner = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
}

/// A borderless, click-through window that is present on every Space and never takes focus.
class OverlayWindow: NSWindow {
  init(
    frame: CGRect, level: NSWindow.Level, isOpaque opaque: Bool,
    behavior: NSWindow.CollectionBehavior
  ) {
    super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    isOpaque = opaque
    backgroundColor = opaque ? .black : .clear
    hasShadow = false
    ignoresMouseEvents = true
    animationBehavior = .none
    isExcludedFromWindowsMenu = true
    self.level = level
    collectionBehavior = behavior
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  // The bar must sit inside the menu-bar area; AppKit would otherwise push it below.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

/// The opaque black strip behind the menu bar of a notched screen.
final class BarWindow: OverlayWindow {
  init(frame: CGRect) {
    super.init(frame: frame, level: OverlayLevel.bar, isOpaque: true, behavior: OverlayBehavior.bar)
  }
}

/// One rounded screen corner: a black mask with a continuous Apple-style corner cut out of it.
final class CornerWindow: OverlayWindow {
  init(corner: ScreenCorner, frame: CGRect, radius: CGFloat = ScreenGeometry.cornerRadius) {
    super.init(
      frame: frame, level: OverlayLevel.corner, isOpaque: false, behavior: OverlayBehavior.corner)
    contentView = CornerView(corner: corner, radius: radius)
  }
}

class CornerView: NSView {
  private let corner: ScreenCorner
  private let radius: CGFloat

  init(corner: ScreenCorner, radius: CGFloat = ScreenGeometry.cornerRadius) {
    self.corner = corner
    self.radius = radius
    super.init(frame: .zero)
    layerContentsRedrawPolicy = .onSetNeedsDisplay
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override var isOpaque: Bool { false }

  override func setFrameSize(_ newSize: NSSize) {
    let changed = frame.size != newSize
    super.setFrameSize(newSize)
    if changed { needsDisplay = true }
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    draw(in: context, bounds: bounds)
  }

  func draw(in context: CGContext, bounds: CGRect) {
    guard !bounds.isNull, !bounds.isInfinite,
          bounds.origin.x.isFinite, bounds.origin.y.isFinite,
          bounds.size.width.isFinite, bounds.size.height.isFinite,
          bounds.size.width > 0, bounds.size.height > 0 else { return }
    let side = min(bounds.size.width, bounds.size.height)
    let effectiveRadius = ScreenGeometry.effectiveCornerRadius(radius, windowSide: side)
    guard effectiveRadius > 0 else { return }
    let cutoutRect = ScreenGeometry.cornerCutoutRect(for: corner, in: bounds)
    guard !cutoutRect.isEmpty else { return }
    // Even-odd fill of bounds + continuous rounded rectangle leaves the interior transparent.
    let cutout = RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous)
      .path(in: cutoutRect).cgPath
    context.saveGState()
    context.clip(to: bounds)
    context.beginPath()
    context.addRect(bounds)
    context.addPath(cutout)
    context.setFillColor(NSColor.black.cgColor)
    context.fillPath(using: .evenOdd)
    context.restoreGState()
  }
}
