import AVFoundation
import ImageIO
import Vision

struct CompositionSuggestion: Equatable {
    let subject: CGRect
}

final class SceneAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onSuggestion: ((CompositionSuggestion?) -> Void)?

    private var lastAnalysis = Date.distantPast
    private let orientationLock = NSLock()
    private var imageOrientation: CGImagePropertyOrientation = .right

    func setOrientation(_ orientation: CGImagePropertyOrientation) {
        orientationLock.lock()
        imageOrientation = orientation
        orientationLock.unlock()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastAnalysis) >= 0.16,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = now

        orientationLock.lock()
        let orientation = imageOrientation
        orientationLock.unlock()

        let people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = false
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        do {
            try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation).perform([people, saliency])
            let person = (people.results ?? []).max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
            let salient = saliency.results?.first?.salientObjects?.max {
                $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
            }
            guard let box = person?.boundingBox ?? salient?.boundingBox else {
                DispatchQueue.main.async { self.onSuggestion?(nil) }
                return
            }
            let suggestion = CompositionSuggestion(subject: box)
            DispatchQueue.main.async { self.onSuggestion?(suggestion) }
        } catch {
            DispatchQueue.main.async { self.onSuggestion?(nil) }
        }
    }
}
