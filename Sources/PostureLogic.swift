import Foundation

/// One measurement of where the head and shoulders are in the camera frame.
/// All positions are fractions of the frame (0...1, y grows upward).
struct Sample: Codable {
    var faceH: Double        // face height
    var faceY: Double        // face centre, vertical
    var neck: Double?        // head height above the shoulder line, in shoulder widths
    var tilt: Double?        // shoulder line angle in degrees

    static func average(_ samples: [Sample]) -> Sample? {
        guard !samples.isEmpty else { return nil }
        func mean(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        return Sample(
            faceH: mean(samples.map(\.faceH))!,
            faceY: mean(samples.map(\.faceY))!,
            neck: mean(samples.compactMap(\.neck)),
            tilt: mean(samples.compactMap(\.tilt))
        )
    }
}

enum Sensitivity: String, CaseIterable {
    case relaxed, normal, strict

    /// Multiplies every threshold: bigger means more drift is allowed.
    var factor: Double {
        switch self {
        case .relaxed: return 1.35
        case .normal: return 1.0
        case .strict: return 0.7
        }
    }

    var label: String { rawValue.capitalized }
}

struct Deviation {
    var score: Double      // 1.0 = at the slouch threshold
    var reason: String     // which signal is the worst
}

/// Where the laptop is. Each mode has its own calibrated good posture.
enum Mode: String, CaseIterable {
    case desk, couch
    var label: String { rawValue.capitalized }
}

enum Posture {
    /// How unlike a calibrated posture a sample is, in either direction.
    /// Used to work out which mode's posture you are closest to.
    static func distance(_ s: Sample, from base: Sample) -> Double {
        var parts = [
            abs(s.faceH / base.faceH - 1) / 0.15,
            abs(s.faceY - base.faceY) / base.faceH / 0.25,
        ]
        if let neck = s.neck, let baseNeck = base.neck, baseNeck > 0 {
            parts.append(abs(1 - neck / baseNeck) / 0.12)
        }
        if let tilt = s.tilt, let baseTilt = base.tilt {
            parts.append(abs(tilt - baseTilt) / 10)
        }
        return parts.max()!
    }

    static func closestMode(to s: Sample, among baselines: [Mode: Sample]) -> Mode? {
        baselines.min { distance(s, from: $0.value) < distance(s, from: $1.value) }?.key
    }

    /// How far the sample has drifted from the calibrated good posture.
    static func deviation(_ s: Sample, from base: Sample, sensitivity: Sensitivity) -> Deviation {
        let k = sensitivity.factor
        var parts: [(Double, String)] = []

        // Leaning toward the screen: the face gets bigger.
        parts.append(((s.faceH / base.faceH - 1) / (0.15 * k), "leaning in"))

        // Sinking in the chair: the head sits lower in the frame.
        parts.append((((base.faceY - s.faceY) / base.faceH) / (0.25 * k), "sinking down"))

        // Hunching: the head drops toward the shoulders.
        if let neck = s.neck, let baseNeck = base.neck, baseNeck > 0 {
            parts.append(((1 - neck / baseNeck) / (0.12 * k), "hunching"))
        }

        // Leaning sideways: the shoulder line tilts.
        if let tilt = s.tilt, let baseTilt = base.tilt {
            parts.append((abs(tilt - baseTilt) / (10 * k), "leaning sideways"))
        }

        let worst = parts.max { $0.0 < $1.0 }!
        return Deviation(score: max(0, worst.0), reason: worst.1)
    }
}

/// Turns a stream of noisy scores into "good", "slouching" and "time to nag".
struct SlouchTracker {
    var holdSeconds: Double = 8        // slouch this long before the first nag
    var repeatSeconds: Double = 30     // nag again if still slouching
    var smoothing: Double = 0.4

    private(set) var smoothed: Double = 0
    private(set) var isSlouching = false
    private var slouchSince: Date?
    private var lastNag: Date?

    mutating func reset() {
        smoothed = 0
        isSlouching = false
        slouchSince = nil
        lastNag = nil
    }

    /// Returns true when it is time to nag.
    mutating func update(score: Double, at now: Date) -> Bool {
        smoothed += smoothing * (score - smoothed)

        // Enter at 1.0, leave at 0.8, so it does not flicker at the edge.
        if isSlouching {
            if smoothed < 0.8 { isSlouching = false }
        } else if smoothed >= 1.0 {
            isSlouching = true
        }

        guard isSlouching else {
            slouchSince = nil
            lastNag = nil
            return false
        }
        if slouchSince == nil { slouchSince = now }
        guard now.timeIntervalSince(slouchSince!) >= holdSeconds else { return false }
        if let last = lastNag, now.timeIntervalSince(last) < repeatSeconds { return false }
        lastNag = now
        return true
    }
}
