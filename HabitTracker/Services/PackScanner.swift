import UIKit
import Vision
import ImageIO
import HabitCore

/// Reads the text on a photo of a medicine pack, on this iPhone, with Apple's
/// Vision text recognition. Nothing is sent anywhere and the photo isn't kept.
enum PackScanner {
    static func read(_ image: UIImage) async -> PackReader.Reading {
        let lines = await recognize(image)
        return PackReader.read(lines)
    }

    static func recognize(_ image: UIImage) async -> [PackReader.Line] {
        guard let cg = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false   // drug names aren't dictionary words
                request.recognitionLanguages = ["en-US"]
                request.minimumTextHeight = 0.015
                let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
                try? handler.perform([request])
                let lines = (request.results ?? []).compactMap { o -> PackReader.Line? in
                    guard let best = o.topCandidates(1).first, best.confidence > 0.3 else { return nil }
                    return PackReader.Line(best.string, height: Double(o.boundingBox.height))
                }
                continuation.resume(returning: lines)
            }
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
