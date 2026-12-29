import AVFoundation
import ImageIO
import Vision

struct CompositionSuggestion: Equatable {
    enum Move: Equatable { case left, right, up, down, hold }
    let subject: CGRect
    let targetX: CGFloat
    let move: Move
}

final class SceneAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onSuggestion: ((CompositionSuggestion?) -> Void)?

    private var lastAnalysis = Date.distantPast
    private var preferredThird: CGFloat = 0.33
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
            let centerX = box.midX
            if centerX < 0.44 { preferredThird = 0.33 }
            if centerX > 0.56 { preferredThird = 0.67 }
            let dx = preferredThird - centerX
            let move: CompositionSuggestion.Move
            if abs(dx) > 0.10 {
                move = dx > 0 ? .left : .right
            } else if box.midY < 0.38 {
                move = .down
            } else if box.midY > 0.68 {
                move = .up
            } else {
                move = .hold
            }
            let suggestion = CompositionSuggestion(subject: box, targetX: preferredThird, move: move)
            DispatchQueue.main.async { self.onSuggestion?(suggestion) }
        } catch {
            DispatchQueue.main.async { self.onSuggestion?(nil) }
        }
    }
}
