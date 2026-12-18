import AVFoundation

enum CameraError: Error, CustomStringConvertible {
    case permissionDenied
    case noCamera
    case configurationFailed(String)

    var description: String {
        switch self {
        case .permissionDenied:
            return "Camera access is off. Turn it on in System Settings → Privacy & Security → Camera."
        case .noCamera:
            return "No camera found."
        case .configurationFailed(let reason):
            return "Couldn't start the camera: \(reason)"
        }
    }
}

/// Owns the capture session. Frames are handed to `onFrame` on a background
/// queue and are never written anywhere (privacy promise).
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()

    /// Called on `videoQueue` for every frame: pixel buffer + presentation time (s).
    var onFrame: ((CVPixelBuffer, TimeInterval) -> Void)?

    private(set) var deviceName = "—"
    private(set) var formatDescription = "—"

    private let sessionQueue = DispatchQueue(label: "trace.camera.session")
    private let videoQueue = DispatchQueue(label: "trace.camera.video", qos: .userInteractive)
    private var isConfigured = false

    func start(completion: @escaping (Result<Void, CameraError>) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run(completion)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                granted ? self.run(completion) : completion(.failure(.permissionDenied))
            }
        default:
            completion(.failure(.permissionDenied))
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func run(_ completion: @escaping (Result<Void, CameraError>) -> Void) {
        sessionQueue.async {
            do {
                if !self.isConfigured {
                    try self.configure()
                    self.isConfigured = true
                }
                if !self.session.isRunning { self.session.startRunning() }
                completion(.success(()))
            } catch let error as CameraError {
                completion(.failure(error))
            } catch {
                completion(.failure(.configurationFailed(error.localizedDescription)))
            }
        }
    }

    private func configure() throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)
                ?? AVCaptureDevice.default(for: .video) else {
            throw CameraError.noCamera
        }
        deviceName = device.localizedName

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.configurationFailed("can't add camera input") }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(output) else { throw CameraError.configurationFailed("can't add video output") }
        session.addOutput(output)

        try chooseLightweightFormat(for: device)
    }

    /// Picks the smallest format that keeps the camera's full widescreen view.
    /// A 4:3 preset like 640×480 would crop the sides and could cut hands off;
    /// a small 16:9 format keeps the full field of view at low processing cost.
    private func chooseLightweightFormat(for device: AVCaptureDevice) throws {
        func dims(_ f: AVCaptureDevice.Format) -> CMVideoDimensions {
            CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        }
        let candidates = device.formats.filter { f in
            let d = dims(f)
            let ratio = Double(d.width) / Double(max(d.height, 1))
            let supports30 = f.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 30 }
            return abs(ratio - 16.0 / 9.0) < 0.02 && d.width >= 640 && supports30
        }
        if let best = candidates.min(by: { dims($0).width < dims($1).width }) {
            // On macOS, setting activeFormat directly overrides the session preset.
            try device.lockForConfiguration()
            device.activeFormat = best
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
            device.unlockForConfiguration()
        } else if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }
        let d = dims(device.activeFormat)
        formatDescription = "\(d.width)×\(d.height) @ 30 fps"
    }

    // MARK: AVCaptureVideoDataOutputSampleBufferDelegate

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        onFrame?(buffer, time)
    }
}
