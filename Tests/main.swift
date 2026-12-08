import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok    \(name)" : "FAIL  \(name)")
    if !ok { failures += 1 }
}

let base = Sample(faceH: 0.25, faceY: 0.60, neck: 0.70, tilt: 0)
func score(_ s: Sample, _ level: Sensitivity = .normal) -> Deviation {
    Posture.deviation(s, from: base, sensitivity: level)
}

// Same posture, and small wobble, are not a slouch.
check(score(base).score == 0, "baseline scores zero")
check(score(Sample(faceH: 0.255, faceY: 0.595, neck: 0.68, tilt: 1.5)).score < 0.5, "small wobble stays low")

// Each signal on its own.
let lean = score(Sample(faceH: 0.30, faceY: 0.60, neck: 0.70, tilt: 0))
check(lean.score >= 1 && lean.reason == "leaning in", "leaning in is caught")
let sink = score(Sample(faceH: 0.25, faceY: 0.52, neck: 0.70, tilt: 0))
check(sink.score >= 1 && sink.reason == "sinking down", "sinking down is caught")
let hunch = score(Sample(faceH: 0.25, faceY: 0.60, neck: 0.54, tilt: 0))
check(hunch.score >= 1 && hunch.reason == "hunching", "hunching is caught")
let side = score(Sample(faceH: 0.25, faceY: 0.60, neck: 0.70, tilt: 12))
check(side.score >= 1 && side.reason == "leaning sideways", "leaning sideways is caught")

// Sitting taller or further back is never a slouch.
check(score(Sample(faceH: 0.22, faceY: 0.66, neck: 0.78, tilt: 0)).score == 0, "sitting taller scores zero")

// Works with no shoulders in view.
check(score(Sample(faceH: 0.30, faceY: 0.60, neck: nil, tilt: nil)).score >= 1, "face-only still catches leaning in")

// Sensitivity moves the threshold.
let mild = Sample(faceH: 0.25, faceY: 0.60, neck: 0.58, tilt: 0)
check(score(mild, .strict).score >= 1 && score(mild, .relaxed).score < 1, "sensitivity changes the verdict")

// Tracker: nags after the hold time, repeats, and resets on recovery.
var tracker = SlouchTracker()
let t0 = Date()
var nags: [Double] = []
var t = 0.0
while t <= 45 {
    if tracker.update(score: 1.5, at: t0.addingTimeInterval(t)) { nags.append(t) }
    t += 0.4
}
check(nags.count == 2, "two nags in 45s of slouching (got \(nags.count))")
check((nags.first ?? 0) >= 8 && (nags.first ?? 99) < 10, "first nag after about 8s (got \(nags.first ?? -1))")
check(nags.count == 2 && nags[1] - nags[0] >= 29.99,"second nag 30s later")

var recovered = false
while t <= 50 {
    _ = tracker.update(score: 0.1, at: t0.addingTimeInterval(t))
    if !tracker.isSlouching { recovered = true }
    t += 0.4
}
check(recovered, "recovers when posture is fixed")

// Desk or couch: picks the calibrated posture you are closest to.
let couch = Sample(faceH: 0.19, faceY: 0.45, neck: 0.55, tilt: 0)
let both: [Mode: Sample] = [.desk: base, .couch: couch]
check(Posture.closestMode(to: Sample(faceH: 0.26, faceY: 0.58, neck: 0.68, tilt: 1), among: both) == .desk, "near desk posture picks desk")
check(Posture.closestMode(to: Sample(faceH: 0.20, faceY: 0.47, neck: 0.52, tilt: 2), among: both) == .couch, "near couch posture picks couch")
check(Posture.closestMode(to: couch, among: [.desk: base]) == .desk, "one calibrated mode is always picked")

// Head angle and couch-only signals.
let faceBase = Sample(faceH: 0.43, faceY: 0.64, neck: nil, tilt: nil, pitch: 5, roll: 0)
func faceOnly(_ pitch: Double, _ roll: Double, faceH: Double = 0.43) -> Sample {
    Sample(faceH: faceH, faceY: 0.64, neck: nil, tilt: nil, pitch: pitch, roll: roll)
}
let nod = Posture.deviation(faceOnly(27, 0), from: faceBase, sensitivity: .normal)
check(nod.score >= 1 && nod.reason == "chin dropping", "chin dropping is caught with only a face in view")
check(Posture.deviation(faceOnly(-25, 0), from: faceBase, sensitivity: .normal).score == 0, "looking up is not a slouch")
let tip = Posture.deviation(faceOnly(5, 18), from: faceBase, sensitivity: .normal)
check(tip.score >= 1 && tip.reason == "head tipping sideways", "head tipping sideways is caught")
check(Posture.deviation(faceOnly(9, 3), from: faceBase, sensitivity: .normal).score < 0.5, "small head movement stays low")
check(Posture.deviation(faceOnly(5, 0, faceH: 0.35), from: faceBase, sensitivity: .normal, mode: .couch).score == 0, "sitting back is not a slouch")
check(Posture.deviation(faceOnly(24, 0), from: Sample(faceH: 0.43, faceY: 0.64), sensitivity: .normal).score == 0, "old calibrations without head angle still work")

// Readings recorded from a real couch session.
let realBase = Sample(faceH: 0.4296, faceY: 0.5749, neck: nil, tilt: nil, pitch: 7.35, roll: 2.2)
func real(_ faceH: Double, _ faceY: Double, _ pitch: Double, _ roll: Double) -> Deviation {
    Posture.deviation(Sample(faceH: faceH, faceY: faceY, neck: nil, tilt: nil, pitch: pitch, roll: roll),
                      from: realBase, sensitivity: .normal, mode: .couch)
}
check(real(0.46, 0.53, 19.42, -4.39).score >= 1, "recorded slouch 1 is caught")
check(real(0.46, 0.52, 16.26, -6.33).score >= 1, "recorded slouch 2 is caught")
check(real(0.46, 0.51, 17.75, -3.16).score >= 1, "recorded slouch 3 is caught")
check(real(0.47, 0.52, 17.75, -1.93).reason == "slumping forward", "it is named slumping forward")
check(real(0.44, 0.60, 3.60, 3.16).score < 0.6, "recorded upright 1 stays low")
check(real(0.42, 0.59, 2.29, 5.45).score < 0.6, "recorded upright 2 stays low")

// Head pushed forward while the shoulders stay put.
let withShoulders = Sample(faceH: 0.40, faceY: 0.60, neck: 0.5, tilt: 0, pitch: 5, roll: 0, shoulderW: 1.0)
let jut = Posture.deviation(Sample(faceH: 0.44, faceY: 0.60, neck: 0.5, tilt: 0, pitch: 5, roll: 0, shoulderW: 1.01),
                            from: withShoulders, sensitivity: .normal)
check(jut.score >= 1 && jut.reason == "head forward", "head forward with still shoulders is caught")
let closer = Posture.deviation(Sample(faceH: 0.42, faceY: 0.60, neck: 0.5, tilt: 0, pitch: 5, roll: 0, shoulderW: 1.05),
                               from: withShoulders, sensitivity: .normal)
check(closer.score < 1, "laptop moving a little closer is not head forward")

// Recorded test: sitting upright, then head pushed forward, far from where
// either mode had been calibrated.
let staleDesk = Sample(faceH: 0.459, faceY: 0.686)
let recordedUpright = Sample(faceH: 0.257, faceY: 0.885, neck: nil, tilt: nil, pitch: -1.7, roll: -2.1)
let recordedForward = Sample(faceH: 0.397, faceY: 0.793, neck: nil, tilt: nil, pitch: 15.1, roll: -1.1)
check(!Posture.fitsCalibration(recordedUpright, base: staleDesk), "a stale calibration is noticed")
check(Posture.deviation(recordedForward, from: staleDesk, sensitivity: .normal).score < 1, "which is why the stale one missed head forward")
check(Posture.fitsCalibration(recordedForward, base: recordedUpright), "a fresh calibration fits")
check(Posture.deviation(recordedForward, from: recordedUpright, sensitivity: .normal).score >= 2, "and catches head forward easily")
check(Posture.fitsCalibration(Sample(faceH: 0.24, faceY: 0.90), base: recordedUpright), "small moves still fit")

// Background watching.
func pattern(shift: Int = 0, gain: Double = 1, offset: Double = 0, noise: Int = 0, flat: Bool = false) -> Scene {
    var cells: [UInt8] = [], valid: [Bool] = []
    for r in 0..<Scene.rows {
        for c in 0..<Scene.cols {
            let x = c + shift
            var value = flat ? 120.0 : 60 + Double((x &* 2654435761 &+ r &* 40503 &+ (x * r) % 7 * 977) % 127)
            value = value * gain + offset + Double(((c * 13 + r * 7) % (2 * noise + 1)) - noise)
            cells.append(UInt8(max(0, min(255, value))))
            valid.append(c < 8 || c >= 24 || r < 4)      // person in the middle
        }
    }
    return Scene(cells: cells, valid: valid)
}
let room = pattern()
check((Scene.similarity(room, pattern(noise: 3)) ?? 0) > 0.95, "same background with noise matches")
check((Scene.similarity(room, pattern(gain: 0.7, offset: 20)) ?? 0) > 0.95, "exposure change still matches")
check((Scene.similarity(room, pattern(shift: 3)) ?? 1) < 0.6, "shifted background does not match")
check(Scene.similarity(room, pattern(flat: true)) == 0, "a plain wall against a detailed room is a different view")
check(Scene.similarity(pattern(flat: true), pattern(flat: true)) == nil, "two plain walls give no verdict")
func gradientWall(shift: Int) -> Scene {
    var cells: [UInt8] = []
    for r in 0..<Scene.rows { for c in 0..<Scene.cols { cells.append(UInt8(150 + (c + shift) + r)) } }
    return Scene(cells: cells, valid: room.valid)
}
check(Scene.similarity(gradientWall(shift: 0), gradientWall(shift: 6)) == nil, "a plain wall with a light gradient gives no verdict either")

var watcher = SceneWatcher()
var reference = room
var events: [(Double, SceneWatcher.Event)] = []
t = 0
while t <= 30 {
    // Still for 5s, laptop moves from 5s to 12s (background keeps changing), then rests.
    let scene = t < 5 ? room : (t < 12 ? pattern(shift: 3 + Int(t * 2.5)) : pattern(shift: 40))
    let event = watcher.update(scene: scene, reference: reference, at: t0.addingTimeInterval(t))
    if event == .settled { reference = scene }      // the app recalibrates here
    if event != .none { events.append((t, event)) }
    t += 0.4
}
check(events.count == 2 && events[0].1 == .moved && events[1].1 == .settled, "laptop move is noticed, then settles (got \(events.map { "\($0.0) \($0.1)" }))")
check(events.count == 2 && events[0].0 >= 8.9 && events[0].0 < 11 && events[1].0 >= 16.9 && events[1].0 < 19, "it waits for the laptop to rest before settling")

var calm = SceneWatcher()
var calmEvents = 0
t = 0
while t <= 30 { if calm.update(scene: pattern(noise: 4), reference: room, at: t0.addingTimeInterval(t)) != .none { calmEvents += 1 }; t += 0.4 }
check(calmEvents == 0, "a still laptop never triggers")

// Nail biting.
let mouth = Mouth.position(faceMinX: 0.4, faceMinY: 0.4, faceW: 0.2, faceH: 0.3)
check(abs(mouth.x - 0.5) < 1e-9 && abs(mouth.y - 0.46) < 1e-9, "mouth sits low in the face box")
let atMouth = Mouth.gap(fingertips: [Point2(x: 0.51, y: 0.47), Point2(x: 0.7, y: 0.2)], mouth: mouth, faceH: 0.3, aspect: 4.0 / 3)!
check(atMouth < 0.1, "a fingertip at the mouth has a small gap")
let onChin = Mouth.gap(fingertips: [Point2(x: 0.5, y: 0.30)], mouth: mouth, faceH: 0.3, aspect: 4.0 / 3)!
check(onChin > 0.35, "a hand under the chin is not at the mouth")
check(Mouth.gap(fingertips: [], mouth: mouth, faceH: 0.3, aspect: 1) == nil, "no hands, no gap")

var bite = BiteTracker()
var biteEvents: [String] = []
t = 0
while t <= 20 {
    // Hand at the mouth from 2s to 9s, with one missed frame at 5s.
    let gap: Double? = (t >= 2 && t < 9 && abs(t - 5) > 0.2) ? 0.1 : nil
    switch bite.update(gap: gap, at: t0.addingTimeInterval(t)) {
    case .started: biteEvents.append("started \(Int(t.rounded()))")
    case .ended(let s): biteEvents.append("ended \(Int(s.rounded()))")
    case .none: break
    }
    t += 0.4
}
check(biteEvents == ["started 4", "ended 7"], "a 7-second bite is one episode of about 7s (got \(biteEvents))")

var brush = BiteTracker()
var brushStarted = false
t = 0
while t <= 10 {
    if case .started = brush.update(gap: (t >= 2 && t < 3) ? 0.1 : 0.9, at: t0.addingTimeInterval(t)) { brushStarted = true }
    t += 0.4
}
check(!brushStarted, "touching your face for a second does not count")

let today = Date()
check(BiteLog.current(stored: BiteLog(day: "2000-01-01", count: 5, seconds: 90), at: today).count == 0, "yesterday's log starts fresh")
check(BiteLog.current(stored: BiteLog(day: BiteLog.dayKey(today), count: 5, seconds: 90), at: today).count == 5, "today's log carries on")
check(BiteLog.format(45) == "45s" && BiteLog.format(125) == "2m 5s" && BiteLog.format(3700) == "1h 1m", "time reads naturally")

// A brief dip never nags.
var brief = SlouchTracker()
var briefNag = false
t = 0
while t <= 5 { if brief.update(score: 1.5, at: t0.addingTimeInterval(t)) { briefNag = true }; t += 0.4 }
while t <= 20 { if brief.update(score: 0.2, at: t0.addingTimeInterval(t)) { briefNag = true }; t += 0.4 }
check(!briefNag, "a 5s dip does not nag")

print(failures == 0 ? "\nAll checks passed" : "\n\(failures) check(s) failed")
exit(failures == 0 ? 0 : 1)
