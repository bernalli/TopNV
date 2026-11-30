import AppKit
import QuartzCore
import TopNVCore
import os

@MainActor
protocol EntranceTiming: AnyObject {
  func start(_ entrance: BarEntrance, returnSignal: Double?, onFrame: @escaping (Double) -> Void,
             onFinish: @escaping () -> Void)
  func surfaceEnded(at time: Double)
  func finishIfOverdue()
  func cancel()
}

/// The presentation can finish before the sample that ends its return signal.
@MainActor
final class EntranceClock: NSObject, EntranceTiming {
  private static let logger = Logger(subsystem: "TopNV", category: "DesktopReturn")
  private let display: UInt32
  private let now: () -> Double
  private let isReduceMotion: () -> Bool
  private let installDisplayLink: ((EntranceClock) -> (() -> Void)?)?
  private var invalidateLink: (() -> Void)?
  private var returnID: String?
  private var sawEnd = false
  private var pacer: EntrancePacer?
  private var onFrame: ((Double) -> Void)?
  private var onFinish: (() -> Void)?

  init(display: UInt32,
       now: @escaping () -> Double = { CACurrentMediaTime() },
       isReduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
       installDisplayLink: ((EntranceClock) -> (() -> Void)?)? = nil) {
    self.display = display
    self.now = now
    self.isReduceMotion = isReduceMotion
    self.installDisplayLink = installDisplayLink
  }

  func start(_ entrance: BarEntrance, returnSignal: Double?, onFrame: @escaping (Double) -> Void,
             onFinish: @escaping () -> Void) {
    cancel()
    guard !isReduceMotion(), let invalidate = makeLink() else { onFinish(); return }
    if let returnSignal, returnSignal.isFinite {
      returnID = "\(display)/\(Int(returnSignal * 1000))"
      record("signalStart", at: returnSignal)
    }
    self.onFrame = onFrame
    self.onFinish = onFinish
    let startNow = now()
    pacer = EntrancePacer(durationMS: entrance.durationMS, initialElapsedMS: entrance.elapsedMS,
                          startTime: startNow, usesReturnTiming: returnSignal != nil)
    // The start plan already contains the first frame, including a preview's initial pause.
    record("animationStart", at: startNow)
    invalidateLink = invalidate
  }

  private func makeLink() -> (() -> Void)? {
    if let installDisplayLink { return installDisplayLink(self) }
    guard let screen = NSScreen.screens.first(where: { $0.displayID == display }) else { return nil }
    let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
    link.add(to: .main, forMode: .common)
    return { link.invalidate() }
  }

  @objc private func tick(_ sender: CADisplayLink) {
    step()
  }

  func stepForTesting() {
    step()
  }

  private func step() {
    guard invalidateLink != nil, var active = pacer else { return }
    if isReduceMotion() {
      cancel()
      return
    }
    let result = active.tick(at: now())
    pacer = active
    switch result {
    case .wait:
      break
    case let .frame(elapsed):
      onFrame?(elapsed)
    case let .finish(reason):
      switch reason {
      case .complete:
        finish("complete", awaitingEnd: false)
      case .signalTimeout:
        finish("signalTimeout", awaitingEnd: true)
      case .overdue:
        finish("overdue", awaitingEnd: true)
      }
    }
  }

  func surfaceEnded(at time: Double) {
    guard returnID != nil, !sawEnd else { return }
    sawEnd = true
    pacer?.surfaceEnded(at: time, receivedAt: now())
    record("signalEnd", at: time)
    if invalidateLink == nil { returnID = nil }
  }

  func finishIfOverdue() {
    guard invalidateLink != nil, let pacer, pacer.isOverdue(at: now()) else { return }
    finish("overdue", awaitingEnd: true)
  }

  func cancel() { finish("cancelled") }

  private func finish(_ reason: String, awaitingEnd: Bool = false) {
    if invalidateLink != nil { record("animationEnd_\(reason)", at: now()) }
    invalidateLink?()
    invalidateLink = nil
    pacer = nil
    if !awaitingEnd || sawEnd { returnID = nil }
    if returnID == nil { sawEnd = false }
    onFrame = nil
    let restore = onFinish
    onFinish = nil
    restore?()
  }

  private func record(_ event: String, at time: Double) {
    guard let returnID, time.isFinite else { return }
    let line = "return=\(returnID) \(event)MS=\(Int(time * 1000))"
    Self.logger.info("\(line, privacy: .public)")
  }
}
