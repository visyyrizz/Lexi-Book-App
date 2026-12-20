import AVFoundation
import CoreImage
import UIKit
import Vision

/// A recognized line in normalized image coordinates (Vision's bottom-left origin).
struct OCRLine {
    let text: String
    let topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint
    /// Character range of each word in `text` and its normalized bounding box.
    let words: [(range: Range<Int>, box: CGRect)]
}

/// Live camera feed that keeps the latest frame so a tap can read text from it.
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "lexi.camera.session")
    private let frameQueue = DispatchQueue(label: "lexi.camera.frames")
    private let output = AVCaptureVideoDataOutput()
    private let lock = NSLock()
    private var latestBuffer: CVPixelBuffer?
    private var device: AVCaptureDevice?
    private var configured = false
    private var zoomAtGestureStart: CGFloat?
    private let ciContext = CIContext()

    // MARK: Lifecycle

    /// Returns an error message if the camera can't be used.
    func start() async -> String? {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { return Self.deniedMessage }
        default:
            return Self.deniedMessage
        }
        return await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                if !configured, let error = configure() {
                    continuation.resume(returning: error)
                    return
                }
                if !session.isRunning { session.startRunning() }
                continuation.resume(returning: nil)
            }
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private static let deniedMessage = "Lexi needs camera access. Turn it on in Settings > Lexi > Camera."

    private func configure() -> String? {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high

        // The dual-wide virtual camera switches to the ultra-wide lens for close-up (macro) focus.
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInDualWideCamera, .builtInWideAngleCamera],
            mediaType: .video, position: .back)
        guard let device = discovery.devices.first,
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return "Couldn't open the camera."
        }
        session.addInput(input)

        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:
                                    kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.setSampleBufferDelegate(self, queue: frameQueue)
        guard session.canAddOutput(output) else { return "Couldn't read camera frames." }
        session.addOutput(output)
        // Deliver portrait frames so they match what's on screen.
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }

        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
            // On virtual devices zoom 1.0 is the ultra-wide; start at the regular "1x" lens.
            if let wide = device.virtualDeviceSwitchOverVideoZoomFactors.first {
                device.videoZoomFactor = CGFloat(truncating: wide)
            }
            device.unlockForConfiguration()
        }
        self.device = device
        configured = true
        return nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock(); latestBuffer = buffer; lock.unlock()
    }

    // MARK: Zoom

    func zoom(magnification: CGFloat, ended: Bool) {
        guard let device else { return }
        let start = zoomAtGestureStart ?? device.videoZoomFactor
        zoomAtGestureStart = ended ? nil : start
        let lower = CGFloat(truncating: device.virtualDeviceSwitchOverVideoZoomFactors.first ?? 1)
        let upper = min(device.maxAvailableVideoZoomFactor, lower * 6)
        let target = min(max(start * magnification, lower), upper)
        sessionQueue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            device.videoZoomFactor = target
            device.unlockForConfiguration()
        }
    }

    // MARK: Reading text

    /// The current frame as an image, plus the buffer to run OCR on.
    func snapshot() -> (image: UIImage, buffer: CVPixelBuffer)? {
        lock.lock(); let buffer = latestBuffer; lock.unlock()
        guard let buffer else { return nil }
        let ciImage = CIImage(cvPixelBuffer: buffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        return (UIImage(cgImage: cgImage), buffer)
    }

    static func recognizeText(in buffer: CVPixelBuffer) async -> [OCRLine] {
        await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["en-US"]
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up)
            guard (try? handler.perform([request])) != nil else { return [] }
            return (request.results ?? []).compactMap { observation -> OCRLine? in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                let text = candidate.string
                var words: [(Range<Int>, CGRect)] = []
                text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { _, range, _, _ in
                    if let box = try? candidate.boundingBox(for: range)?.boundingBox {
                        let lower = text.distance(from: text.startIndex, to: range.lowerBound)
                        let upper = text.distance(from: text.startIndex, to: range.upperBound)
                        words.append((lower..<upper, box))
                    }
                }
                return OCRLine(text: text, topLeft: observation.topLeft, topRight: observation.topRight,
                               bottomRight: observation.bottomRight, bottomLeft: observation.bottomLeft,
                               words: words)
            }
        }.value
    }
}
