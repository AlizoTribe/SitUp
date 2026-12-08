import AVFoundation
import Vision

/// Watches the webcam and reports a posture Sample a few times a second.
/// Frames are analysed on this Mac and never stored or sent anywhere.
final class PostureCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Failure { case denied, noCamera }

    /// Called on the main thread. nil means nobody is in view.
    /// Called on the main thread with the posture sample, the background, and how
    /// close the nearest fingertip is to your mouth (in face heights, nil when no
    /// hand or face is found).
    var onSample: ((Sample?, Scene?, Double?) -> Void)?
    var onFailure: ((Failure) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "situp.camera")
    private var configured = false
    private(set) var shoulderConfidence = -1.0
    private var lastScene: Scene?
    private var lastMouthGap: Double?
    /// The last face seen, so a hand covering the face can still be placed.
    private var lastFace: (box: CGRect, at: Date)?
    private var lastAnalysis = Date.distantPast
    private let interval: TimeInterval = 0.4

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self else { return }
            guard granted else {
                DispatchQueue.main.async { self.onFailure?(.denied) }
                return
            }
            self.queue.async {
                if !self.configured && !self.configure() {
                    DispatchQueue.main.async { self.onFailure?(.noCamera) }
                    return
                }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    /// Whether macOS Center Stage was auto-framing SitUp's camera before SitUp turned it off.
    private(set) var centerStageWasOn = false

    private func configure() -> Bool {
        // Center Stage keeps your face the same size and in the middle of the
        // picture, which hides exactly the leaning in and sinking down SitUp is
        // looking for. Take control of it and keep it off, for the full view.
        centerStageWasOn = AVCaptureDevice.isCenterStageEnabled
        AVCaptureDevice.centerStageControlMode = .app
        AVCaptureDevice.isCenterStageEnabled = false
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        // 4:3 on purpose: on a MacBook the widescreen modes crop the top and
        // bottom of the picture, which pushes the shoulders out of view.
        session.sessionPreset = .vga640x480
        guard session.canAddInput(input) else { session.commitConfiguration(); return false }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        // Ask for a format whose first plane is plain brightness, for the background grid.
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { session.commitConfiguration(); return false }
        session.addOutput(output)
        session.commitConfiguration()
        configured = true
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastAnalysis) >= interval,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = now
        let sample = analyse(pixels)
        let scene = lastScene
        let gap = lastMouthGap
        DispatchQueue.main.async { self.onSample?(sample, scene, gap) }
    }

    /// Shrinks the frame to a small brightness grid and marks the cells the person covers.
    private func makeScene(_ pixels: CVPixelBuffer, face box: CGRect) -> Scene? {
        guard CVPixelBufferGetPlaneCount(pixels) >= 1 else { return nil }
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(pixels, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixels, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
        let luma = base.assumingMemoryBound(to: UInt8.self)
        let cols = Scene.cols, rows = Scene.rows, sub = 4

        var cells = [UInt8](repeating: 0, count: cols * rows)
        var valid = [Bool](repeating: false, count: cols * rows)
        for r in 0..<rows {
            for c in 0..<cols {
                var sum = 0
                for sy in 0..<sub {
                    for sx in 0..<sub {
                        let x = min(width - 1, ((c * sub + sx) * 2 + 1) * width / (cols * sub * 2))
                        let y = min(height - 1, ((r * sub + sy) * 2 + 1) * height / (rows * sub * 2))
                        sum += Int(luma[y * stride + x])
                    }
                }
                cells[r * cols + c] = UInt8(sum / (sub * sub))

                // Keep only background: beside the head or above it, never below the chin.
                let nx = (Double(c) + 0.5) / Double(cols)
                let ny = 1 - (Double(r) + 0.5) / Double(rows)
                let aboveChin = ny > Double(box.minY) - 0.2 * Double(box.height)
                let beside = abs(nx - Double(box.midX)) > 1.1 * Double(box.width)
                let aboveHead = ny > Double(box.maxY) + 0.25 * Double(box.height)
                valid[r * cols + c] = aboveChin && (beside || aboveHead)
            }
        }
        return Scene(cells: cells, valid: valid)
    }

    private func analyse(_ pixels: CVPixelBuffer) -> Sample? {
        let faces = VNDetectFaceRectanglesRequest()
        let body = VNDetectHumanBodyPoseRequest()
        let hands = VNDetectHumanHandPoseRequest()
        hands.maximumHandCount = 2
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        try? handler.perform([faces, body, hands])
        let aspect = Double(CVPixelBufferGetWidth(pixels)) / Double(CVPixelBufferGetHeight(pixels))

        // Fingertips near the mouth. A hand at the mouth often hides part of the
        // face, so fall back on where the face was a moment ago.
        let found = faces.results?.max(by: { $0.boundingBox.height < $1.boundingBox.height })
        if let found { lastFace = (found.boundingBox, Date()) }
        lastMouthGap = nil
        if let faceBox = found?.boundingBox ?? lastFace.flatMap({ Date().timeIntervalSince($0.at) < 3 ? $0.box : nil }) {
            let tips: [VNHumanHandPoseObservation.JointName] = [.thumbTip, .indexTip, .middleTip, .ringTip, .littleTip]
            var points: [Point2] = []
            for hand in hands.results ?? [] {
                for joint in tips {
                    if let p = try? hand.recognizedPoint(joint), p.confidence > 0.3 {
                        points.append(Point2(x: Double(p.location.x), y: Double(p.location.y)))
                    }
                }
            }
            let mouth = Mouth.position(faceMinX: Double(faceBox.minX), faceMinY: Double(faceBox.minY),
                                       faceW: Double(faceBox.width), faceH: Double(faceBox.height))
            lastMouthGap = Mouth.gap(fingertips: points, mouth: mouth, faceH: Double(faceBox.height), aspect: aspect)
        }

        // The biggest face is the person at the desk.
        guard let face = faces.results?.max(by: { $0.boundingBox.height < $1.boundingBox.height })
        else { lastScene = nil; return nil }
        let box = face.boundingBox
        lastScene = makeScene(pixels, face: box)
        var sample = Sample(faceH: Double(box.height), faceY: Double(box.midY), neck: nil, tilt: nil)
        sample.pitch = face.pitch.map { $0.doubleValue * 180 / .pi }
        sample.roll = face.roll.map { $0.doubleValue * 180 / .pi }

        // For diagnostics: how sure Vision is about the weaker shoulder (-1 = no body found).
        shoulderConfidence = -1
        if let pose = body.results?.first,
           let l = try? pose.recognizedPoint(.leftShoulder),
           let r = try? pose.recognizedPoint(.rightShoulder) {
            shoulderConfidence = Double(min(l.confidence, r.confidence))
        }
        if let pose = body.results?.first,
           let l = try? pose.recognizedPoint(.leftShoulder),
           let r = try? pose.recognizedPoint(.rightShoulder),
           l.confidence > 0.5, r.confidence > 0.5 {
            let (a, b) = l.location.x < r.location.x ? (l.location, r.location) : (r.location, l.location)
            // Measure across in frame heights, so it compares with face height.
            let dx = Double(b.x - a.x) * aspect, dy = Double(b.y - a.y)
            let width = hypot(dx, dy)
            if width > 0.05 {
                sample.shoulderW = width
                let midY = Double(a.y + b.y) / 2
                sample.neck = (Double(box.midY) - midY) / width
                sample.tilt = atan2(dy, dx) * 180 / .pi
            }
        }
        return sample
    }
}
