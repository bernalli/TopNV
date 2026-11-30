/// Advances an entrance animation in bounded frame steps so heavy system load never skips
/// the entire visible expansion in one jump, while keeping an absolute wall-clock ceiling
/// if display-link callbacks stop arriving.
public struct EntrancePacer: Equatable, Sendable {
  /// Maximum animation time (ms) advanced by a single tick.
  /// At 60 Hz (16.67 ms), 120 Hz (8.33 ms) or one dropped 60 Hz frame (33.33 ms), real frame
  /// deltas pass through unchanged; longer load stalls are capped so intermediate frames play.
  public static let maxFrameStepMS = 1000.0 / 30.0
  /// Silence threshold (ms) without any tick before treating the display link as dead.
  public static let overdueSilenceMS = 750.0
  /// Absolute wall-clock ceiling (ms) ensuring a live but heavily throttled clock still finishes.
  public static let maxWallClockMS = 2000.0

  public enum FinishReason: Equatable, Sendable {
    case complete
    case signalTimeout
    case overdue
  }

  public enum Step: Equatable, Sendable {
    case wait
    case frame(Double)
    case finish(FinishReason)
  }

  private let durationMS: Double
  private let startWallTime: Double
  private var lastTickWallTime: Double
  private var pacedMS: Double
  private var timing: ReturnTiming?

  public init(durationMS: Double, initialElapsedMS: Double, startTime: Double, usesReturnTiming: Bool) {
    self.durationMS = durationMS
    self.startWallTime = startTime
    self.lastTickWallTime = startTime
    self.pacedMS = initialElapsedMS
    self.timing = usesReturnTiming ? ReturnTiming() : nil
  }

  public mutating func tick(at now: Double) -> Step {
    guard now.isFinite, startWallTime.isFinite, lastTickWallTime.isFinite,
          durationMS.isFinite, durationMS > 0, pacedMS.isFinite else {
      return .finish(.overdue)
    }
    let wallElapsedMS = max(0, (now - startWallTime) * 1000)
    if wallElapsedMS >= Self.maxWallClockMS {
      return .finish(.overdue)
    }
    let rawDeltaMS = max(0, (now - lastTickWallTime) * 1000)
    lastTickWallTime = max(lastTickWallTime, now)
    let remainingPauseMS = max(0, -pacedMS)
    pacedMS += min(rawDeltaMS, remainingPauseMS + Self.maxFrameStepMS)
    if pacedMS < 0 {
      return .wait
    }
    let elapsed = timing.map { $0.progress(at: pacedMS) * durationMS } ?? pacedMS
    if elapsed >= durationMS {
      return .finish(timing?.usesTimeout == true ? .signalTimeout : .complete)
    }
    return .frame(elapsed)
  }

  public mutating func surfaceEnded(at signalTime: Double, receivedAt now: Double) {
    guard timing != nil, signalTime.isFinite, now.isFinite,
          startWallTime.isFinite, lastTickWallTime.isFinite, pacedMS.isFinite else { return }
    let pendingDeltaMS = min(max(0, (now - lastTickWallTime) * 1000), Self.maxFrameStepMS)
    let currentPacedMS = max(0, pacedMS + pendingDeltaMS)
    timing?.surfaceEnded(at: currentPacedMS, receivedAt: currentPacedMS)
  }

  public func isOverdue(at now: Double) -> Bool {
    guard now.isFinite, startWallTime.isFinite, lastTickWallTime.isFinite,
          durationMS.isFinite, durationMS > 0, pacedMS.isFinite else { return true }
    let wallElapsedMS = (now - startWallTime) * 1000
    let silenceMS = (now - lastTickWallTime) * 1000
    return wallElapsedMS >= Self.maxWallClockMS
      || (wallElapsedMS >= durationMS && silenceMS >= Self.overdueSilenceMS)
  }
}
