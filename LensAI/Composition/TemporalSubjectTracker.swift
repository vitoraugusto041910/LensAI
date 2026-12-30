import CoreGraphics
import Foundation

public struct CompositionSuggestion: Equatable {
    public let subject: CGRect
    public let targetFrame: CGRect
    public let isReliable: Bool
    public let horizonAngle: CGFloat?

    public init(subject: CGRect, targetFrame: CGRect? = nil, isReliable: Bool, horizonAngle: CGFloat? = nil) {
        self.subject = subject
        self.targetFrame = targetFrame ?? subject
        self.isReliable = isReliable
        self.horizonAngle = horizonAngle
    }
}

/// Smooths Vision boxes, rejects brief subject switches, and keeps a short-lived position
/// through detector misses. All rectangles use normalized top-left preview coordinates.
public final class TemporalSubjectTracker {
    public private(set) var currentRect: CGRect?
    public private(set) var lastValidTime: TimeInterval?
    private var previousRawRect: CGRect?
    private var stableSampleCount = 0
    private var pendingRect: CGRect?
    private var pendingSampleCount = 0
    private var isTransitioning = false
    private var transitionSampleCount = 0

    private let holdDuration: TimeInterval = 0.45
    private let smoothing: CGFloat = 0.30
    private let jitterDeadband: CGFloat = 0.004
    private let continuityCenterDelta: CGFloat = 0.20
    private let continuitySizeDelta: CGFloat = 0.18

    public init() {}

    public func reset() {
        currentRect = nil
        lastValidTime = nil
        previousRawRect = nil
        stableSampleCount = 0
        pendingRect = nil
        pendingSampleCount = 0
        isTransitioning = false
        transitionSampleCount = 0
    }

    public func update(candidate: CGRect?, at time: TimeInterval) -> CompositionSuggestion? {
        guard time.isFinite else { return nil }
        guard let candidate = Self.unitRect(candidate) else {
            guard let currentRect, let lastValidTime, time - lastValidTime <= holdDuration else {
                reset()
                return nil
            }
            return CompositionSuggestion(subject: currentRect, isReliable: false)
        }

        guard let currentRect else {
            currentRect = candidate
            previousRawRect = candidate
            lastValidTime = time
            stableSampleCount = 0
            return CompositionSuggestion(subject: candidate, isReliable: false)
        }

        if let lastValidTime, time - lastValidTime > holdDuration {
            reset()
            return update(candidate: candidate, at: time)
        }

        lastValidTime = time

        if isTransitioning {
            let transitionedRect = Self.interpolate(currentRect, toward: candidate, amount: 0.28)
            self.currentRect = transitionedRect
            transitionSampleCount += 1
            if Self.centerDistance(transitionedRect, candidate) < 0.075 || transitionSampleCount >= 8 {
                isTransitioning = false
                transitionSampleCount = 0
                pendingRect = nil
                pendingSampleCount = 0
            }
            previousRawRect = candidate
            stableSampleCount = 0
            return CompositionSuggestion(subject: transitionedRect, isReliable: false)
        }

        if Self.isAbruptSubjectChange(from: currentRect, to: candidate) {
            if let pendingRect,
               (Self.centerDistance(pendingRect, candidate) < 0.11 || Self.intersectionOverUnion(pendingRect, candidate) > 0.08) {
                pendingSampleCount += 1
                self.pendingRect = Self.interpolate(pendingRect, toward: candidate, amount: 0.45)
            } else {
                pendingRect = candidate
                pendingSampleCount = 1
            }
            stableSampleCount = 0
            if pendingSampleCount >= 3 {
                isTransitioning = true
                transitionSampleCount = 0
                let transitionStart = Self.interpolate(currentRect, toward: candidate, amount: 0.20)
                self.currentRect = transitionStart
                previousRawRect = candidate
                return CompositionSuggestion(subject: transitionStart, isReliable: false)
            }
            previousRawRect = candidate
            return CompositionSuggestion(subject: currentRect, isReliable: false)
        }

        pendingRect = nil
        pendingSampleCount = 0
        // Reliability measures continuity of the tracked detection, not whether the
        // camera or subject stayed still. Guide must remain available while panning.
        let rawDelta = previousRawRect.map { Self.centerDistance($0, candidate) } ?? .greatestFiniteMagnitude
        let sizeDelta = previousRawRect.map { Self.sizeDistance($0, candidate) } ?? .greatestFiniteMagnitude
        if rawDelta <= continuityCenterDelta && sizeDelta <= continuitySizeDelta {
            stableSampleCount += 1
        } else {
            stableSampleCount = 0
        }
        previousRawRect = candidate
        self.currentRect = Self.smooth(currentRect, toward: candidate, amount: smoothing, deadband: jitterDeadband)
        guard let smoothedRect = self.currentRect else { return nil }
        return CompositionSuggestion(subject: smoothedRect, isReliable: stableSampleCount >= 4)
    }

    private static func unitRect(_ rect: CGRect?) -> CGRect? {
        guard let rect, rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else { return nil }
        let clipped = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return clipped.isNull || clipped.width <= 0 || clipped.height <= 0 ? nil : clipped
    }

    private static func isAbruptSubjectChange(from old: CGRect, to new: CGRect) -> Bool {
        let oldArea = max(old.width * old.height, 0.0001)
        let newArea = max(new.width * new.height, 0.0001)
        let areaRatio = max(oldArea / newArea, newArea / oldArea)
        return centerDistance(old, new) > 0.32 || areaRatio > 5 || intersectionOverUnion(old, new) < 0.01 && centerDistance(old, new) > 0.18
    }

    private static func smooth(_ old: CGRect, toward new: CGRect, amount: CGFloat, deadband: CGFloat) -> CGRect {
        func value(_ a: CGFloat, _ b: CGFloat) -> CGFloat { abs(b - a) <= deadband ? a : a + (b - a) * amount }
        return CGRect(x: value(old.minX, new.minX), y: value(old.minY, new.minY),
                      width: value(old.width, new.width), height: value(old.height, new.height))
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    private static func interpolate(_ old: CGRect, toward new: CGRect, amount: CGFloat) -> CGRect {
        CGRect(x: old.minX + (new.minX - old.minX) * amount,
               y: old.minY + (new.minY - old.minY) * amount,
               width: old.width + (new.width - old.width) * amount,
               height: old.height + (new.height - old.height) * amount)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    private static func centerDistance(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        hypot(lhs.midX - rhs.midX, lhs.midY - rhs.midY)
    }

    private static func sizeDistance(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        max(abs(lhs.width - rhs.width), abs(lhs.height - rhs.height))
    }

    private static func intersectionOverUnion(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let overlap = lhs.intersection(rhs)
        guard !overlap.isNull else { return 0 }
        let overlapArea = overlap.width * overlap.height
        let totalArea = lhs.width * lhs.height + rhs.width * rhs.height - overlapArea
        return totalArea > 0 ? overlapArea / totalArea : 0
    }
}
