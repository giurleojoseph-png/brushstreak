import Foundation

/// Two-minute timer based on wall-clock end times, so it stays right in the background.
struct BrushTimer: Equatable, Sendable {
    static let duration: TimeInterval = 120
    static let sections = 4

    enum Phase: Equatable, Sendable {
        case idle
        case running(end: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    private(set) var phase: Phase = .idle

    func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .idle: return Self.duration
        case .running(let end): return min(max(0, end.timeIntervalSince(now)), Self.duration)
        case .paused(let remaining): return remaining
        case .finished: return 0
        }
    }

    /// 0…3: which quarter of the mouth to brush.
    func section(at now: Date) -> Int {
        let elapsed = Self.duration - remaining(at: now)
        return min(Self.sections - 1, Int(elapsed / (Self.duration / Double(Self.sections))))
    }

    mutating func start(at now: Date) {
        switch phase {
        case .idle, .finished: phase = .running(end: now.addingTimeInterval(Self.duration))
        case .paused(let remaining): phase = .running(end: now.addingTimeInterval(remaining))
        case .running: break
        }
    }

    mutating func pause(at now: Date) {
        guard case .running = phase else { return }
        let left = remaining(at: now)
        phase = left > 0 ? .paused(remaining: left) : .finished
    }

    mutating func reset() { phase = .idle }

    /// Returns true exactly once, when the timer reaches zero.
    mutating func tick(at now: Date) -> Bool {
        guard case .running(let end) = phase, now >= end else { return false }
        phase = .finished
        return true
    }
}
