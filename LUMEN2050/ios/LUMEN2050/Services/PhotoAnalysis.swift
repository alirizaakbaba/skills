import LumenCore
import UIKit
import Vision

/// A photo that cannot be analysed, explained in words the person can act on.
struct ScanProblem: Error {
    let message: String
}

enum ImagePreparation {
    /// Redraws the photo upright and smaller. Redrawing also drops location and camera metadata.
    static func prepared(_ image: UIImage, longEdge: CGFloat = 1568) -> UIImage {
        let scale = min(1, longEdge / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func base64JPEG(_ image: UIImage) throws -> String {
        guard let data = image.jpegData(compressionQuality: 0.8) else {
            throw ScanProblem(message: "Fotoğraf okunamadı.")
        }
        return data.base64EncodedString()
    }
}

/// On-device checks and measurements made with Apple's Vision framework before anything is uploaded.
enum OnDeviceVision {
    static func checkFace(in image: UIImage) async throws {
        let cgImage = try cgImage(image)
        try await Task.detached(priority: .userInitiated) {
            let request = VNDetectFaceRectanglesRequest()
            try VNImageRequestHandler(cgImage: cgImage).perform([request])
            let faces = request.results ?? []
            guard let face = faces.first else {
                throw ScanProblem(message: "Yüz bulunamadı. Yüzünü çerçevenin ortasına getir.")
            }
            guard faces.count == 1 else {
                throw ScanProblem(message: "Fotoğrafta yalnızca senin yüzün olmalı.")
            }
            guard face.boundingBox.width >= 0.25 else {
                throw ScanProblem(message: "Kameraya biraz daha yaklaş.")
            }
            if let yaw = face.yaw?.doubleValue, abs(yaw) > 0.4 {
                throw ScanProblem(message: "Kameraya düz bak.")
            }
        }.value
    }

    /// Confirms one person is visible down to the knees and measures torso proportions when possible.
    static func measureBody(in image: UIImage) async throws -> Silhouette.Proportions? {
        let cgImage = try cgImage(image)
        return try await Task.detached(priority: .userInitiated) {
            let pose = VNDetectHumanBodyPoseRequest()
            let segmentation = VNGeneratePersonSegmentationRequest()
            segmentation.qualityLevel = .accurate
            segmentation.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try VNImageRequestHandler(cgImage: cgImage).perform([pose, segmentation])

            let people = pose.results ?? []
            guard let person = people.first else {
                throw ScanProblem(message: "Vücut bulunamadı. Baştan dizlere kadar görünecek şekilde dur.")
            }
            guard people.count == 1 else {
                throw ScanProblem(message: "Fotoğrafta yalnızca sen olmalısın.")
            }

            let joints = try person.recognizedPoints(.all)
            func point(_ name: VNHumanBodyPoseObservation.JointName) -> Silhouette.Point? {
                guard let joint = joints[name], joint.confidence > 0.3 else { return nil }
                // Vision measures from the bottom left.
                return Silhouette.Point(x: joint.location.x, y: 1 - joint.location.y)
            }
            guard let leftShoulder = point(.leftShoulder), let rightShoulder = point(.rightShoulder),
                  let leftHip = point(.leftHip), let rightHip = point(.rightHip),
                  point(.leftKnee) != nil || point(.rightKnee) != nil
            else {
                throw ScanProblem(message: "Omuzlar, kalça ve dizler görünmeli. Telefonu biraz uzağa koy.")
            }

            guard let buffer = segmentation.results?.first?.pixelBuffer, let mask = mask(from: buffer) else {
                return nil
            }
            return Silhouette.proportions(mask: mask, torso: .init(
                leftShoulder: leftShoulder, rightShoulder: rightShoulder, leftHip: leftHip, rightHip: rightHip))
        }.value
    }

    private static func cgImage(_ image: UIImage) throws -> CGImage {
        guard let cgImage = image.cgImage else { throw ScanProblem(message: "Fotoğraf okunamadı.") }
        return cgImage
    }

    private static func mask(from buffer: CVPixelBuffer) -> Silhouette.Mask? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var pixels = [UInt8]()
        pixels.reserveCapacity(width * height)
        for row in 0..<height {
            let start = base.advanced(by: row * rowBytes).assumingMemoryBound(to: UInt8.self)
            pixels.append(contentsOf: UnsafeBufferPointer(start: start, count: width))
        }
        return Silhouette.Mask(width: width, height: height, pixels: pixels)
    }
}
