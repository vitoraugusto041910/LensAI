import CoreGraphics
import Foundation

public enum CompositionSubjectKind: Equatable {
    case person
    case salientRegion
}

public struct CompositionCandidate: Equatable {
    public let rect: CGRect
    public let kind: CompositionSubjectKind
    public let confidence: CGFloat

    public init(rect: CGRect, kind: CompositionSubjectKind, confidence: CGFloat = 1) {
        self.rect = rect
        self.kind = kind
        self.confidence = confidence
    }
}

public struct CompositionPlan: Equatable {
    public let subject: CGRect
    public let targetFrame: CGRect
    public let score: CGFloat
    public let kind: CompositionSubjectKind

    public init(subject: CGRect, targetFrame: CGRect, score: CGFloat, kind: CompositionSubjectKind = .salientRegion) {
        self.subject = subject
        self.targetFrame = targetFrame
        self.score = score
        self.kind = kind
    }
}

/// Scene-agnostic framing heuristics. Scores visible candidates and creates a stable
/// reference frame; it does not classify scene semantics or invent image content.
public enum CompositionEngine {
    public static func bestPlan(from candidates: [CompositionCandidate]) -> CompositionPlan? {
        candidates.compactMap { candidate -> CompositionPlan? in
            let rect = candidate.rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
            let area = rect.width * rect.height
            let edgeClearance = min(min(rect.minX, rect.minY), min(1 - rect.maxX, 1 - rect.maxY))
            let thirdDistance = [1.0 / 3.0, 2.0 / 3.0].map { abs(rect.midX - $0) }.min() ?? 0.5
            let sizeFit = candidate.kind == .person
                ? 1 - min(abs(rect.height - 0.34) / 0.55, 1)
                : 1 - min(abs(sqrt(area) - 0.25) / 0.5, 1)
            let score = min(max(candidate.confidence, 0), 1) * 0.50
                + sizeFit * 0.24
                + (1 - min(thirdDistance / 0.5, 1)) * 0.16
                + min(max(edgeClearance / 0.12, 0), 1) * 0.10
            let frame = recommendedFrame(around: rect, kind: candidate.kind)
            return CompositionPlan(subject: rect, targetFrame: frame, score: score, kind: candidate.kind)
        }.max { $0.score < $1.score }
    }

    public static func recommendedFrame(around subject: CGRect, kind: CompositionSubjectKind) -> CGRect {
        let width = min(max(subject.width * (kind == .person ? 2.15 : 2.3), 0.26), 0.72)
        let height = min(max(subject.height * (kind == .person ? 1.72 : 2.1), 0.24), 0.68)
        let third = subject.midX < 0.5 ? 1.0 / 3.0 : 2.0 / 3.0
        let x = min(max(third - width / 2, 0.02), 0.98 - width)
        let y = min(max(subject.midY - height / 2, 0.06), 0.92 - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

public enum PhotoCropGeometry {
    public static func centeredCropRect(sourceSize: CGSize, targetAspectRatio: CGFloat) -> CGRect? {
        guard sourceSize.width.isFinite, sourceSize.height.isFinite, targetAspectRatio.isFinite,
              sourceSize.width > 0, sourceSize.height > 0, targetAspectRatio > 0 else { return nil }
        let sourceRatio = sourceSize.width / sourceSize.height
        if sourceRatio > targetAspectRatio {
            let width = sourceSize.height * targetAspectRatio
            return CGRect(x: (sourceSize.width - width) / 2, y: 0, width: width, height: sourceSize.height)
        }
        let height = sourceSize.width / targetAspectRatio
        return CGRect(x: 0, y: (sourceSize.height - height) / 2, width: sourceSize.width, height: height)
    }
}

public enum GuideDirection: String, Equatable {
    case left, right, up, down, rotate, zoomIn, zoomOut, hold, achieved, unavailable
}

/// Pure geometric Guide rules, including completion hysteresis for natural hand motion.
public final class GuideEvaluator {
    private var inToleranceSamples = 0
    private var outOfToleranceSamples = 0
    public private(set) var isAchieved = false

    public init() {}

    public func reset() {
        inToleranceSamples = 0
        outOfToleranceSamples = 0
        isAchieved = false
    }

    public func evaluate(subject: CGRect?, target: CGRect, horizonAngle: CGFloat?, isReliable: Bool) -> GuideDirection {
        guard let subject, subject.width > 0, subject.height > 0 else {
            inToleranceSamples = 0
            return .unavailable
        }
        if let angle = horizonAngle, angle.isFinite, abs(angle) > 0.10 { return .rotate }
        let dx = target.midX - subject.midX
        let dy = target.midY - subject.midY
        let widthRatio = subject.width / max(target.width, 0.01)
        let heightRatio = subject.height / max(target.height, 0.01)
        let direction: GuideDirection?
        // Moving the phone shifts the scene in the opposite screen direction.
        if abs(dx) > 0.055 { direction = dx > 0 ? .left : .right }
        else if abs(dy) > 0.060 { direction = dy > 0 ? .up : .down }
        else if widthRatio > 0.88 || heightRatio > 0.88 { direction = .zoomOut }
        else if widthRatio < 0.32 && heightRatio < 0.32 { direction = .zoomIn }
        else { direction = nil }
        if let direction {
            inToleranceSamples = 0
            if isAchieved {
                outOfToleranceSamples += 1
                if outOfToleranceSamples >= 2 { isAchieved = false; outOfToleranceSamples = 0 }
            }
            return direction
        }
        guard isReliable else { inToleranceSamples = 0; return isAchieved ? .achieved : .hold }
        inToleranceSamples += 1
        if inToleranceSamples >= 3 { isAchieved = true }
        outOfToleranceSamples = 0
        return isAchieved ? .achieved : .hold
    }
}
