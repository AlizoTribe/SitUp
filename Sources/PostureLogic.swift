import Foundation

/// One measurement of where the head and shoulders are in the camera frame.
/// All positions are fractions of the frame (0...1, y grows upward).
struct Sample: Codable {
    var faceH: Double        // face height
    var faceY: Double        // face centre, vertical
    var neck: Double?        // head height above the shoulder line, in shoulder widths
    var tilt: Double?        // shoulder line angle in degrees
    var pitch: Double?       // head nodding forward or back, in degrees
    var roll: Double?        // head tipping toward a shoulder, in degrees
    var shoulderW: Double?   // shoulder width, in frame heights

    static func average(_ samples: [Sample]) -> Sample? {
        guard !samples.isEmpty else { return nil }
        func mean(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        return Sample(
            faceH: mean(samples.map(\.faceH))!,
            faceY: mean(samples.map(\.faceY))!,
            neck: mean(samples.compactMap(\.neck)),
            tilt: mean(samples.compactMap(\.tilt)),
            pitch: mean(samples.compactMap(\.pitch)),
            roll: mean(samples.compactMap(\.roll)),
            shoulderW: mean(samples.compactMap(\.shoulderW))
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
        // The camera looks up at you from a lap and straight at you on a desk,
        // so head angle is a strong hint for which mode you are in.
        if let pitch = s.pitch, let basePitch = base.pitch {
            parts.append(abs(pitch - basePitch) / 15)
        }
        return parts.max()!
    }

    /// False when you are sitting well outside the calibrated position in a way
    /// that is not a slouch: much further from the camera, or much higher in the
    /// picture. It means you or the laptop moved, and the calibration is stale.
    static func fitsCalibration(_ s: Sample, base: Sample) -> Bool {
        let further = s.faceH / base.faceH < 0.8
        let higher = (s.faceY - base.faceY) / base.faceH > 0.5
        return !(further || higher)
    }

    static func closestMode(to s: Sample, among baselines: [Mode: Sample]) -> Mode? {
        baselines.min { distance(s, from: $0.value) < distance(s, from: $1.value) }?.key
    }

    /// How far the sample has drifted from the calibrated good posture.
    static func deviation(_ s: Sample, from base: Sample, sensitivity: Sensitivity,
                          mode: Mode = .desk) -> Deviation {
        let k = sensitivity.factor
        var parts: [(Double, String)] = []

        // Leaning toward the screen: the face gets bigger.
        let lean = (s.faceH / base.faceH - 1) / (0.10 * k)
        parts.append((lean, "leaning in"))

        // Sinking in the chair: the head sits lower in the frame.
        let sink = ((base.faceY - s.faceY) / base.faceH) / (0.25 * k)
        parts.append((sink, "sinking down"))

        // Hunching: the head drops toward the shoulders.
        if let neck = s.neck, let baseNeck = base.neck, baseNeck > 0 {
            parts.append(((1 - neck / baseNeck) / (0.2 * k), "hunching"))
        }

        // Leaning sideways: the shoulder line tilts.
        if let tilt = s.tilt, let baseTilt = base.tilt {
            parts.append((abs(tilt - baseTilt) / (10 * k), "leaning sideways"))
        }

        // Head angle works with only the face in view, which matters when the
        // shoulders are out of frame.
        // Head pushed toward the screen while the shoulders stay back: the face
        // grows compared with the shoulders. Unlike "leaning in", this does not
        // change when the laptop itself moves.
        if let w = s.shoulderW, let baseW = base.shoulderW, w > 0, baseW > 0 {
            parts.append((((s.faceH / w) / (base.faceH / baseW) - 1) / (0.08 * k), "head forward"))
        }

        var nod = 0.0
        if let pitch = s.pitch, let basePitch = base.pitch {
            // Only chin-down counts. Looking up or leaning your head back is not a slouch.
            nod = max(0, pitch - basePitch) / (20 * k)
            parts.append((nod, "chin dropping"))
        }

        // A real slump moves all three a little at once: closer, lower, chin down.
        // None may cross its own line, so also judge them together.
        parts.append(((max(0, lean) + max(0, sink) + nod) / 1.6, "slumping forward"))
        if let roll = s.roll, let baseRoll = base.roll {
            parts.append((abs(roll - baseRoll) / (15 * k), "head tipping sideways"))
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
