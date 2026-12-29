import AVFoundation
import ImageIO
import Vision

final class SceneAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onSuggestion: ((CompositionSuggestion?) -> Void)?

    private var lastAnalysisTime = -Double.infinity
    private let configurationLock = NSLock()
    private var imageOrientation: CGImagePropertyOrientation = .right
    private var isMirrored = false
    private var previewSize = CGSize.zero
    private let trackerLock = NSLock()
    private let tracker = TemporalSubjectTracker()

    func setConfiguration(orientation: CGImagePropertyOrientation, isMirrored: Bool, previewSize: CGSize) {
        configurationLock.lock()
        let changed = self.imageOrientation != orientation || self.isMirrored != isMirrored || self.previewSize != previewSize
        self.imageOrientation = orientation
        self.isMirrored = isMirrored
        self.previewSize = previewSize
        configurationLock.unlock()
        if changed { resetTracking() }
    }

    func resetTracking() {
        trackerLock.lock()
        tracker.reset()
        trackerLock.unlock()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastAnalysisTime >= 0.16,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysisTime = now

        configurationLock.lock()
        let orientation = imageOrientation
        let mirrored = isMirrored
        let viewport = previewSize
        configurationLock.unlock()
        guard viewport.width > 0, viewport.height > 0 else { return }

        let people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = false
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        do {
            try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation).perform([people, saliency])
            let person = (people.results ?? []).max {
                $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
            }
            let salient = saliency.results?.first?.salientObjects?.max {
                $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
            }
            let visionRect = person?.boundingBox ?? salient?.boundingBox
            let previewRect = visionRect.flatMap {
                PreviewCoordinateMapper.mapVisionRect(
                    $0,
                    pixelBufferSize: CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer)),
                    orientation: orientation,
                    isMirrored: mirrored,
                    viewportSize: viewport
                )
            }
            publish(track(previewRect, at: now))
        } catch {
            publish(track(nil, at: now))
        }
    }

    private func track(_ candidate: CGRect?, at time: TimeInterval) -> CompositionSuggestion? {
        trackerLock.lock()
        defer { trackerLock.unlock() }
        return tracker.update(candidate: candidate, at: time)
    }

    private func publish(_ suggestion: CompositionSuggestion?) {
        DispatchQueue.main.async { [weak self] in self?.onSuggestion?(suggestion) }
    }
}
