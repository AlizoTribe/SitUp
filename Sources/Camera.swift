import AVFoundation
import Vision

/// Watches the webcam and reports a posture Sample a few times a second.
/// Frames are analysed on this Mac and never stored or sent anywhere.
final class PostureCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Failure { case denied, noCamera }

    /// Called on the main thread. nil means nobody is in view.
    var onSample: ((Sample?) -> Void)?
    var onFailure: ((Failure) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "situp.camera")
    private var configured = false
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

    private func configure() -> Bool {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        session.sessionPreset = .vga640x480
        guard session.canAddInput(input) else { session.commitConfiguration(); return false }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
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
        DispatchQueue.main.async { self.onSample?(sample) }
    }

    private func analyse(_ pixels: CVPixelBuffer) -> Sample? {
        let faces = VNDetectFaceRectanglesRequest()
        let body = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        try? handler.perform([faces, body])

        // The biggest face is the person at the desk.
        guard let face = faces.results?.max(by: { $0.boundingBox.height < $1.boundingBox.height })
        else { return nil }
        let box = face.boundingBox
        var sample = Sample(faceH: Double(box.height), faceY: Double(box.midY), neck: nil, tilt: nil)
        sample.pitch = face.pitch.map { $0.doubleValue * 180 / .pi }
        sample.roll = face.roll.map { $0.doubleValue * 180 / .pi }

        if let pose = body.results?.first,
           let l = try? pose.recognizedPoint(.leftShoulder),
           let r = try? pose.recognizedPoint(.rightShoulder),
           l.confidence > 0.3, r.confidence > 0.3 {
            let (a, b) = l.location.x < r.location.x ? (l.location, r.location) : (r.location, l.location)
            let width = Double(hypot(b.x - a.x, b.y - a.y))
            if width > 0.05 {
                let midY = Double(a.y + b.y) / 2
                sample.neck = (Double(box.midY) - midY) / width
                sample.tilt = Double(atan2(b.y - a.y, b.x - a.x)) * 180 / .pi
            }
        }
        return sample
    }
}
