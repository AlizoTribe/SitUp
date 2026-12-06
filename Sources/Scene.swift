import Foundation

/// A coarse picture of the background behind you: the camera frame shrunk to a
/// small grid of brightness values, with the cells you cover marked invalid.
/// Comparing two of these tells whether the laptop moved (the background
/// shifted) or only you did (the background stayed put).
struct Scene: Codable {
    static let cols = 32
    static let rows = 24

    var cells: [UInt8]     // brightness per cell, row by row from the top
    var valid: [Bool]      // false where the person is

    /// 1.0 = the same background, near 0 = a different one. nil when there is
    /// too little background in view, or it is too plain to compare.
    ///
    /// It compares the differences between neighbouring cells (edges and texture)
    /// rather than raw brightness. A plain wall with a soft light gradient looks
    /// the same wherever the camera points, so raw brightness would always say
    /// "same"; with differences, such a wall correctly gives no verdict.
    static func similarity(_ a: Scene, _ b: Scene) -> Double? {
        guard a.cells.count == cols * rows, b.cells.count == cols * rows else { return nil }
        var xs: [Double] = [], ys: [Double] = []
        func both(_ i: Int) -> Bool { a.valid[i] && b.valid[i] }
        for r in 0..<rows {
            for c in 0..<cols {
                let i = r * cols + c
                guard both(i) else { continue }
                if c + 1 < cols, both(i + 1) {
                    xs.append(Double(a.cells[i + 1]) - Double(a.cells[i]))
                    ys.append(Double(b.cells[i + 1]) - Double(b.cells[i]))
                }
                if r + 1 < rows, both(i + cols) {
                    xs.append(Double(a.cells[i + cols]) - Double(a.cells[i]))
                    ys.append(Double(b.cells[i + cols]) - Double(b.cells[i]))
                }
            }
        }
        let n = Double(xs.count)
        guard xs.count >= 60 else { return nil }
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for k in 0..<xs.count {
            sxx += (xs[k] - mx) * (xs[k] - mx)
            syy += (ys[k] - my) * (ys[k] - my)
            sxy += (xs[k] - mx) * (ys[k] - my)
        }
        let sdx = (sxx / n).squareRoot(), sdy = (syy / n).squareRoot()
        // Both plain: nothing to compare. One plain and the other clearly not:
        // the camera now points somewhere else, which is itself the answer.
        if sdx < 2 && sdy < 2 { return nil }
        if sdx < 2 || sdy < 2 { return max(sdx, sdy) >= 4 ? 0 : nil }
        return sxy / (n * sdx * sdy)
    }

    /// How much edge and texture the visible background has. Below about 2 it
    /// is too plain to tell whether the camera moved.
    var texture: Double {
        var ds: [Double] = []
        for r in 0..<Scene.rows {
            for c in 0..<Scene.cols - 1 where valid[r * Scene.cols + c] && valid[r * Scene.cols + c + 1] {
                ds.append(Double(cells[r * Scene.cols + c + 1]) - Double(cells[r * Scene.cols + c]))
            }
        }
        guard ds.count >= 20 else { return 0 }
        let m = ds.reduce(0, +) / Double(ds.count)
        return (ds.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(ds.count)).squareRoot()
    }
}

/// Decides when the laptop has moved and when it has come to rest again.
struct SceneWatcher {
    enum Event { case none, moved, settled }

    var movedBelow = 0.6       // match with the calibrated background below this = moved
    var movedSeconds = 4.0     // for this long
    var stillAbove = 0.9       // frame-to-frame match above this = holding still
    var stillSeconds = 5.0     // for this long

    private(set) var isUnsettled = false
    private(set) var lastMatch: Double?
    private(set) var lastStep: Double?
    private var lowSince: Date?
    private var stillSince: Date?
    private var previous: Scene?

    mutating func reset() {
        isUnsettled = false
        lowSince = nil
        stillSince = nil
    }

    mutating func update(scene: Scene, reference: Scene, at now: Date) -> Event {
        lastMatch = Scene.similarity(scene, reference)
        lastStep = previous.flatMap { Scene.similarity(scene, $0) }
        previous = scene

        if !isUnsettled {
            guard let match = lastMatch, match < movedBelow else {
                lowSince = nil
                return .none
            }
            if lowSince == nil { lowSince = now }
            guard now.timeIntervalSince(lowSince!) >= movedSeconds else { return .none }
            isUnsettled = true
            stillSince = nil
            return .moved
        }

        guard let step = lastStep, step >= stillAbove else {
            stillSince = nil
            return .none
        }
        if stillSince == nil { stillSince = now }
        guard now.timeIntervalSince(stillSince!) >= stillSeconds else { return .none }
        reset()
        return .settled
    }
}
