import AVFoundation
import UIKit

/// The three back lenses of the phone, by the number printed in the Camera app.
enum Lens: String, CaseIterable, Identifiable, Codable {
    case ultraWide = "0.5", wide = "1", tele = "3"

    var id: String { rawValue }

    var deviceType: AVCaptureDevice.DeviceType {
        switch self {
        case .ultraWide: return .builtInUltraWideCamera
        case .wide: return .builtInWideAngleCamera
        case .tele: return .builtInTelephotoCamera
        }
    }
}

enum CameraError: Error {
    case noCamera, cannotAddInput, cannotAddOutput, noPhotoData, notRunning
}

/// Owns the capture session and takes stills on demand. All session work
/// happens on one private queue.
final class Camera: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "crowdcamera.session")
    private var input: AVCaptureDeviceInput?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var waiting: [Int64: PhotoWaiter] = [:]

    static func available() -> [Lens] {
        Lens.allCases.filter { AVCaptureDevice.default($0.deviceType, for: .video, position: .back) != nil }
    }

    static func allowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func start(lens: Lens) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.configure(lens: lens)
                    if !self.session.isRunning { self.session.startRunning() }
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure(lens: Lens) throws {
        guard let device = AVCaptureDevice.default(lens.deviceType, for: .video, position: .back) else {
            throw CameraError.noCamera
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo

        if let old = input { session.removeInput(old) }
        let fresh = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(fresh) else { throw CameraError.cannotAddInput }
        session.addInput(fresh)
        input = fresh

        if !session.outputs.contains(output) {
            guard session.canAddOutput(output) else { throw CameraError.cannotAddOutput }
            session.addOutput(output)
        }
        output.maxPhotoQualityPrioritization = .balanced
        output.maxPhotoDimensions = Self.photoSize(for: device)
        if output.isZeroShutterLagSupported { output.isZeroShutterLagEnabled = true }
        if output.isResponsiveCaptureSupported { output.isResponsiveCaptureEnabled = true }
        if output.isFastCapturePrioritizationSupported { output.isFastCapturePrioritizationEnabled = true }

        tune(device)
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
    }

    /// About 12 megapixels: sharp enough for a 1080 px card after a hard crop,
    /// quick enough for three shots a second.
    private static func photoSize(for device: AVCaptureDevice) -> CMVideoDimensions {
        let sizes = device.activeFormat.supportedMaxPhotoDimensions.sorted { $0.width < $1.width }
        return sizes.first { $0.width >= 4000 } ?? sizes.last ?? CMVideoDimensions(width: 4032, height: 3024)
    }

    /// A dark room and laughing people: keep the shutter quick so faces stay
    /// sharp, and run the sensor slower to spare the battery.
    private func tune(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let quick = CMTime(value: 1, timescale: 60)
            let format = device.activeFormat
            if quick >= format.minExposureDuration, quick <= format.maxExposureDuration {
                device.activeMaxExposureDuration = quick
            }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if format.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }) {
                let slow = CMTime(value: 1, timescale: 15)
                device.activeVideoMinFrameDuration = slow
                device.activeVideoMaxFrameDuration = slow
            }
        } catch {
            // The defaults still take pictures.
        }
    }

    /// Takes one still and hands back the HEIC data.
    func shoot() async throws -> Data {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, Error>) in
            queue.async {
                guard self.session.isRunning else { done.resume(throwing: CameraError.notRunning); return }
                let settings: AVCapturePhotoSettings
                if self.output.availablePhotoCodecTypes.contains(.hevc) {
                    settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
                } else {
                    settings = AVCapturePhotoSettings()
                }
                settings.flashMode = .off
                settings.photoQualityPrioritization = .balanced
                settings.maxPhotoDimensions = self.output.maxPhotoDimensions
                if let connection = self.output.connection(with: .video), let rotation = self.rotation {
                    let angle = rotation.videoRotationAngleForHorizonLevelCapture
                    if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
                }
                let waiter = PhotoWaiter { [self] id, result in
                    self.queue.async { self.waiting[id] = nil }
                    done.resume(with: result)
                }
                self.waiting[settings.uniqueID] = waiter
                self.output.capturePhoto(with: settings, delegate: waiter)
            }
        }
    }
}

/// One per shot: the photo output keeps its delegate only weakly.
private final class PhotoWaiter: NSObject, AVCapturePhotoCaptureDelegate {
    private let finish: (Int64, Result<Data, Error>) -> Void
    private var data: Data?

    init(finish: @escaping (Int64, Result<Data, Error>) -> Void) { self.finish = finish }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if error == nil { data = photo.fileDataRepresentation() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error {
            finish(resolvedSettings.uniqueID, .failure(error))
        } else if let data {
            finish(resolvedSettings.uniqueID, .success(data))
        } else {
            finish(resolvedSettings.uniqueID, .failure(CameraError.noPhotoData))
        }
    }
}
