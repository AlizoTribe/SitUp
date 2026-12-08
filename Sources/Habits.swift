import Foundation

/// Where things are in the camera picture, in Vision's coordinates:
/// 0...1 across and up, origin at the bottom left.
struct Point2 { var x: Double; var y: Double }

enum Mouth {
    /// The mouth sits about a fifth of the way up a Vision face box.
    static func position(faceMinX: Double, faceMinY: Double, faceW: Double, faceH: Double) -> Point2 {
        Point2(x: faceMinX + faceW / 2, y: faceMinY + 0.2 * faceH)
    }

    /// How close the nearest fingertip is to the mouth, in face heights.
    /// `aspect` is the frame's width over its height, so across and up use the same unit.
    static func gap(fingertips: [Point2], mouth: Point2, faceH: Double, aspect: Double) -> Double? {
        guard faceH > 0, !fingertips.isEmpty else { return nil }
        return fingertips.map { hypot(($0.x - mouth.x) * aspect, $0.y - mouth.y) / faceH }.min()
    }
}

/// Turns "a fingertip is at the mouth" readings into biting episodes and time.
struct BiteTracker {
    var nearGap = 0.35          // fingertip within this many face heights of the mouth
    var startSeconds = 1.5      // at the mouth this long before it counts
    var endSeconds = 2.5        // away from the mouth this long before it stops

    enum Event { case none, started, ended(seconds: Double) }

    private(set) var isBiting = false
    private(set) var episodeStart: Date?
    private var nearSince: Date?
    private var awaySince: Date?
    private var lastNear: Date?

    mutating func reset() {
        isBiting = false
        episodeStart = nil
        nearSince = nil
        awaySince = nil
        lastNear = nil
    }

    /// Seconds of the current episode so far.
    func ongoing(at now: Date) -> Double {
        episodeStart.map { now.timeIntervalSince($0) } ?? 0
    }

    mutating func update(gap: Double?, at now: Date) -> Event {
        let near = (gap ?? .infinity) <= nearGap
        if near {
            awaySince = nil
            lastNear = now
            if nearSince == nil { nearSince = now }
            if !isBiting, now.timeIntervalSince(nearSince!) >= startSeconds {
                isBiting = true
                episodeStart = nearSince
                return .started
            }
            return .none
        }
        nearSince = nil
        guard isBiting else { return .none }
        if awaySince == nil { awaySince = now }
        guard now.timeIntervalSince(awaySince!) >= endSeconds else { return .none }
        // The episode lasted until the hand last left the mouth.
        let seconds = (lastNear ?? now).timeIntervalSince(episodeStart ?? now)
        reset()
        return .ended(seconds: max(0, seconds))
    }
}

/// Today's biting count and time, kept between launches and reset each day.
struct BiteLog: Codable {
    var day: String
    var count = 0
    var seconds = 0.0

    static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// The log for the day of `date`; a stored log from another day starts fresh.
    static func current(stored: BiteLog?, at date: Date) -> BiteLog {
        let key = dayKey(date)
        if let stored, stored.day == key { return stored }
        return BiteLog(day: key)
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \((s % 3600) / 60)m"
    }
}
