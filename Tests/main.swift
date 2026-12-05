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
let hunch = score(Sample(faceH: 0.25, faceY: 0.60, neck: 0.58, tilt: 0))
check(hunch.score >= 1 && hunch.reason == "hunching", "hunching is caught")
let side = score(Sample(faceH: 0.25, faceY: 0.60, neck: 0.70, tilt: 12))
check(side.score >= 1 && side.reason == "leaning sideways", "leaning sideways is caught")

// Sitting taller or further back is never a slouch.
check(score(Sample(faceH: 0.22, faceY: 0.66, neck: 0.78, tilt: 0)).score == 0, "sitting taller scores zero")

// Works with no shoulders in view.
check(score(Sample(faceH: 0.30, faceY: 0.60, neck: nil, tilt: nil)).score >= 1, "face-only still catches leaning in")

// Sensitivity moves the threshold.
let mild = Sample(faceH: 0.25, faceY: 0.60, neck: 0.63, tilt: 0)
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

// A brief dip never nags.
var brief = SlouchTracker()
var briefNag = false
t = 0
while t <= 5 { if brief.update(score: 1.5, at: t0.addingTimeInterval(t)) { briefNag = true }; t += 0.4 }
while t <= 20 { if brief.update(score: 0.2, at: t0.addingTimeInterval(t)) { briefNag = true }; t += 0.4 }
check(!briefNag, "a 5s dip does not nag")

print(failures == 0 ? "\nAll checks passed" : "\n\(failures) check(s) failed")
exit(failures == 0 ? 0 : 1)
