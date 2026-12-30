import CoreGraphics
import XCTest
@testable import LensAIGeometry

final class CompositionGuideTests: XCTestCase {
    func testPersonCandidateWinsOverWeakSmallSaliencyRegion() throws {
        let person = CompositionCandidate(rect: CGRect(x: 0.12, y: 0.20, width: 0.22, height: 0.40), kind: .person, confidence: 0.95)
        let texture = CompositionCandidate(rect: CGRect(x: 0.54, y: 0.45, width: 0.05, height: 0.06), kind: .salientRegion, confidence: 0.2)
        XCTAssertEqual(try XCTUnwrap(CompositionEngine.bestPlan(from: [texture, person])).kind, .person)
    }

    func testRecommendedFrameContainsSubjectAndUsesThirds() throws {
        let subject = CGRect(x: 0.12, y: 0.24, width: 0.20, height: 0.35)
        let frame = CompositionEngine.recommendedFrame(around: subject, kind: .person)
        XCTAssertTrue(frame.contains(CGPoint(x: subject.midX, y: subject.midY)))
        XCTAssertEqual(frame.midX, 1.0 / 3.0, accuracy: 0.06)
    }

    func testGuidePrioritizesPanThenTiltThenZoom() {
        let guide = GuideEvaluator()
        let target = CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6)
        XCTAssertEqual(guide.evaluate(subject: CGRect(x: 0.60, y: 0.2, width: 0.2, height: 0.3), target: target, horizonAngle: nil, isReliable: true), .right)
        XCTAssertEqual(guide.evaluate(subject: CGRect(x: 0.40, y: 0.45, width: 0.2, height: 0.3), target: target, horizonAngle: nil, isReliable: true), .down)
        XCTAssertEqual(guide.evaluate(subject: CGRect(x: 0.26, y: 0.21, width: 0.48, height: 0.58), target: target, horizonAngle: nil, isReliable: true), .zoomOut)
        XCTAssertEqual(guide.evaluate(subject: CGRect(x: 0.45, y: 0.425, width: 0.10, height: 0.15), target: target, horizonAngle: nil, isReliable: true), .zoomIn)
    }

    func testHorizonCorrectionTakesPriority() {
        let guide = GuideEvaluator()
        XCTAssertEqual(guide.evaluate(subject: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), target: CGRect(x: 0.4, y: 0.4, width: 0.3, height: 0.3), horizonAngle: 0.2, isReliable: true), .rotate)
    }

    func testCompletionNeedsThreeConsecutiveReliableSamples() {
        let guide = GuideEvaluator()
        let subject = CGRect(x: 0.4, y: 0.35, width: 0.2, height: 0.3)
        let target = CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6)
        XCTAssertEqual(guide.evaluate(subject: subject, target: target, horizonAngle: nil, isReliable: true), .hold)
        XCTAssertEqual(guide.evaluate(subject: subject, target: target, horizonAngle: nil, isReliable: false), .hold)
        XCTAssertEqual(guide.evaluate(subject: subject, target: target, horizonAngle: nil, isReliable: true), .hold)
        XCTAssertEqual(guide.evaluate(subject: subject, target: target, horizonAngle: nil, isReliable: true), .hold)
        XCTAssertEqual(guide.evaluate(subject: subject, target: target, horizonAngle: nil, isReliable: true), .achieved)
    }

    func testTemporaryLossDoesNotClaimCompletion() {
        let guide = GuideEvaluator()
        XCTAssertEqual(guide.evaluate(subject: nil, target: .zero, horizonAngle: nil, isReliable: false), .unavailable)
        XCTAssertFalse(guide.isAchieved)
    }

    func testSixteenNineCropCentersInsideFourThreeSource() throws {
        let crop = try XCTUnwrap(PhotoCropGeometry.centeredCropRect(sourceSize: CGSize(width: 4000, height: 3000), targetAspectRatio: 16.0 / 9.0))
        XCTAssertEqual(crop.width, 4000, accuracy: 0.001)
        XCTAssertEqual(crop.height, 2250, accuracy: 0.001)
        XCTAssertEqual(crop.width / crop.height, 16.0 / 9.0, accuracy: 0.0001)
        XCTAssertEqual(crop.midY, 1500, accuracy: 0.001)
    }

    func testPortraitAspectRatioCropUsesPortraitRatio() throws {
        let crop = try XCTUnwrap(PhotoCropGeometry.centeredCropRect(sourceSize: CGSize(width: 3000, height: 4000), targetAspectRatio: 9.0 / 16.0))
        XCTAssertEqual(crop.width, 2250, accuracy: 0.001)
        XCTAssertEqual(crop.height, 4000, accuracy: 0.001)
        XCTAssertEqual(crop.midX, 1500, accuracy: 0.001)
    }
}
