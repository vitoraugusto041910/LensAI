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
        let horizon = VNDetectHorizonRequest()
        do {
            try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation).perform([people, saliency, horizon])
            let pixelSize = CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
            func mapped(_ rect: CGRect) -> CGRect? {
                PreviewCoordinateMapper.mapVisionRect(rect, pixelBufferSize: pixelSize, orientation: orientation,
                                                      isMirrored: mirrored, viewportSize: viewport)
            }
            var candidates = (people.results ?? []).compactMap { observation -> CompositionCandidate? in
                guard let rect = mapped(observation.boundingBox) else { return nil }
                return CompositionCandidate(rect: rect, kind: .person, confidence: CGFloat(observation.confidence))
            }
            let salientObjects = saliency.results?.first?.salientObjects ?? []
            candidates += salientObjects.prefix(5).compactMap { observation in
                mapped(observation.boundingBox).map { CompositionCandidate(rect: $0, kind: .salientRegion) }
            }
            guard let plan = CompositionEngine.bestPlan(from: candidates) else {
                publish(track(nil, at: now))
                return
            }
            let tracked = track(plan.subject, at: now)
            let angle = horizon.results?.first?.angle
            let suggestion = tracked.map {
                CompositionSuggestion(subject: $0.subject,
                                      targetFrame: CompositionEngine.recommendedFrame(around: $0.subject, kind: plan.kind),
                                      isReliable: $0.isReliable, horizonAngle: angle)
            }
            publish(suggestion)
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
