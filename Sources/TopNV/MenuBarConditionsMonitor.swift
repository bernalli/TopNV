import AppKit
import ObjectiveC
import TopNVCore

/// Observes the menu bar's effective appearance using TopNV's own status item while visible,
/// or a zero-width probe with collapsed window padding while TopNV's icon is hidden.
@MainActor
final class MenuBarConditionsMonitor {
  private weak var statusItem: NSStatusItem?
  private(set) var probe: NSStatusItem?
  private(set) weak var observedButton: NSStatusBarButton?
  private var visibilityObservation: NSKeyValueObservation?
  private var appearanceObservation: NSKeyValueObservation?
  private var probeResizeObserver: NSObjectProtocol?
  private var probePlaced = false
  private var clampingPadding = false
  private var stopped = false
  var onChange: (() -> Void)?

  init(statusItem: NSStatusItem? = nil) {
    self.statusItem = statusItem
    if let statusItem {
      visibilityObservation = statusItem.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
        MainActor.assumeIsolated {
          guard let self, !self.stopped else { return }
          self.followStatusItem()
          self.onChange?()
        }
      }
    }
    followStatusItem()
  }

  func appearance(on screen: NSScreen) -> KeyedOverlayState.Appearance {
    guard let button = observedButton else { return .unknown }
    return Self.appearance(of: button, on: screen)
  }

  /// A probe supplies evidence only for its own display once placed in the menu bar.
  /// Never reuse its light appearance on another display whose wallpaper/menu bar may be dark.
  static func appearance(of button: NSButton, on screen: NSScreen) -> KeyedOverlayState.Appearance {
    guard let window = button.window, window.frame.height > 0,
          Self.isWindow(window, on: screen) else { return .unknown }
    return Self.appearance(of: button.effectiveAppearance)
  }

  /// A window without area intersects no screen, so `NSWindow.screen` cannot be relied on for the
  /// zero-width probe. Its display is the one whose frame holds the probe's position.
  static func isWindow(_ window: NSWindow, on screen: NSScreen) -> Bool {
    guard window.frame.width <= 0 else { return window.screen == screen }
    return Self.position(of: window.frame, isOn: screen.frame)
  }

  /// Half-open bounds so a probe on the shared edge of two displays belongs to exactly one.
  static func position(of windowFrame: NSRect, isOn screenFrame: NSRect) -> Bool {
    windowFrame.minX >= screenFrame.minX && windowFrame.minX < screenFrame.maxX
      && windowFrame.midY >= screenFrame.minY && windowFrame.midY < screenFrame.maxY
  }

  static func appearance(of appearance: NSAppearance) -> KeyedOverlayState.Appearance {
    switch appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark]) {
    case .aqua?, .vibrantLight?: return .light
    case .darkAqua?, .vibrantDark?: return .dark
    default: return .unknown
    }
  }

  func stop() {
    stopped = true
    visibilityObservation = nil
    appearanceObservation = nil
    onChange = nil
    removeProbe()
    observedButton = nil
  }

  private func followStatusItem() {
    guard !stopped else { return }
    let button: NSStatusBarButton?
    if let statusItem, statusItem.isVisible {
      removeProbe()
      button = statusItem.button
    } else {
      ensureProbe()
      button = probe?.button
    }
    if button !== observedButton || appearanceObservation == nil {
      observedButton = button
      appearanceObservation = button?.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.onChange?() }
      }
    }
  }

  private func ensureProbe() {
    guard probe == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: 0)
    item.isVisible = true
    item.button?.setAccessibilityElement(false)
    probe = item
    guard let window = item.button?.window else { return }
    probePlaced = window.frame.height > 0
    collapsePadding(on: window)
    probeResizeObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didResizeNotification, object: window, queue: nil
    ) { [weak self, weak window] _ in
      MainActor.assumeIsolated {
        guard let self, let window, !self.stopped else { return }
        if window.frame.width > 0 { self.collapsePadding(on: window) }
        let placed = window.frame.height > 0
        if placed != self.probePlaced {
          self.probePlaced = placed
          self.onChange?()
        }
      }
    }
  }

  private func removeProbe() {
    if let observer = probeResizeObserver {
      NotificationCenter.default.removeObserver(observer)
      probeResizeObserver = nil
    }
    probePlaced = false
    guard let probe else { return }
    if observedButton === probe.button {
      appearanceObservation = nil
      observedButton = nil
    }
    NSStatusBar.system.removeStatusItem(probe)
    self.probe = nil
  }

  /// AppKit gives zero-length status items external padding (16 pt on macOS 27), leaving a
  /// visible gap between neighboring menu bar icons. Clear those paddings safely when present.
  private func collapsePadding(on window: NSWindow) {
    guard !clampingPadding else { return }
    clampingPadding = true
    defer { clampingPadding = false }
    Self.clearPadding(on: window, getter: "externalItemContentPadding", setter: "setExternalItemContentPadding:")
    Self.clearPadding(on: window, getter: "internalItemContentPadding", setter: "setInternalItemContentPadding:")
  }

  private static func clearPadding(on window: NSWindow, getter: String, setter: String) {
    guard let cls = object_getClass(window) else { return }
    let getSelector = NSSelectorFromString(getter)
    if let getMethod = class_getInstanceMethod(cls, getSelector),
       method_getNumberOfArguments(getMethod) == 2,
       returnType(of: getMethod) == "d" {
      typealias Getter = @convention(c) (AnyObject, Selector) -> Double
      let current = unsafeBitCast(method_getImplementation(getMethod), to: Getter.self)(window, getSelector)
      guard current != 0 else { return }
    }
    let setSelector = NSSelectorFromString(setter)
    guard let setMethod = class_getInstanceMethod(cls, setSelector),
          method_getNumberOfArguments(setMethod) == 3,
          returnType(of: setMethod) == "v",
          argumentType(of: setMethod, at: 2) == "d" else { return }
    typealias Setter = @convention(c) (AnyObject, Selector, Double) -> Void
    unsafeBitCast(method_getImplementation(setMethod), to: Setter.self)(window, setSelector, 0)
  }

  private static func returnType(of method: Method) -> String {
    let raw = method_copyReturnType(method)
    defer { free(raw) }
    return String(cString: raw)
  }

  private static func argumentType(of method: Method, at index: UInt32) -> String? {
    guard let raw = method_copyArgumentType(method, index) else { return nil }
    defer { free(raw) }
    return String(cString: raw)
  }
}
