import AVFoundation
import SwiftUI
import UIKit

/// Owns the capture session. All session work happens on `queue`.
final class CameraController: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "lumen.camera")
    private var position: AVCaptureDevice.Position
    private var completion: ((UIImage?) -> Void)?

    init(position: AVCaptureDevice.Position) {
        self.position = position
    }

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
    }

    /// Reports false when there is no usable camera.
    func start(_ ready: @escaping @Sendable (Bool) -> Void) {
        queue.async { [self] in
            let configured = !session.inputs.isEmpty || configure()
            if configured, !session.isRunning { session.startRunning() }
            ready(configured)
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func flip() {
        queue.async { [self] in
            position = position == .front ? .back : .front
            _ = configure()
        }
    }

    func capture(_ completion: @escaping (UIImage?) -> Void) {
        queue.async { [self] in
            guard session.isRunning, output.connection(with: .video) != nil else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.completion = completion
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    private func configure() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        session.inputs.forEach(session.removeInput)
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return false }
        session.addInput(input)
        if !session.outputs.contains(output) {
            guard session.canAddOutput(output) else { return false }
            session.addOutput(output)
        }
        return true
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = error == nil ? photo.fileDataRepresentation().flatMap(UIImage.init(data:)) : nil
        queue.async { [self] in
            let done = completion
            completion = nil
            DispatchQueue.main.async { done?(image) }
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
