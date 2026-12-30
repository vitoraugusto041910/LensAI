import CoreGraphics
import XCTest
@testable import LensAIGeometry

final class TemporalSubjectTrackerTests: XCTestCase {
    func testSmoothsSmallPositionJitter() throws {
        let tracker = TemporalSubjectTracker()
        _ = tracker.update(candidate: CGRect(x: 0.30, y: 0.30, width: 0.20, height: 0.25), at: 0)
        let result = try XCTUnwrap(tracker.update(candidate: CGRect(x: 0.303, y: 0.30, width: 0.20, height: 0.25), at: 0.16))

        XCTAssertEqual(result.subject.minX, 0.30, accuracy: 0.001)
        XCTAssertFalse(result.isReliable)
    }

    func testReliabilityRequiresContinuousDetectionAndSurvivesCameraMotion() throws {
        let tracker = TemporalSubjectTracker()
        let box = CGRect(x: 0.32, y: 0.28, width: 0.22, height: 0.30)
        _ = tracker.update(candidate: box, at: 0)
        var result: CompositionSuggestion?
        for sample in 1...4 {
            result = tracker.update(candidate: box, at: Double(sample) * 0.16)
        }

        XCTAssertTrue(try XCTUnwrap(result).isReliable)
        let moved = try XCTUnwrap(tracker.update(candidate: box.offsetBy(dx: 0.03, dy: 0), at: 0.80))
        XCTAssertTrue(moved.isReliable, "Tracking reliability should not require a stationary subject or camera")
    }

    func testKeepsLastPositionBrieflyAfterDetectionMiss() throws {
        let tracker = TemporalSubjectTracker()
        let box = CGRect(x: 0.30, y: 0.25, width: 0.24, height: 0.32)
        _ = tracker.update(candidate: box, at: 1.0)
        let held = try XCTUnwrap(tracker.update(candidate: nil, at: 1.30))

        assertRect(held.subject, equals: box)
        XCTAssertFalse(held.isReliable)
        XCTAssertNil(tracker.update(candidate: nil, at: 1.50))
    }

    func testConfirmsAndSmoothlyTransitionsToANewSubject() throws {
        let tracker = TemporalSubjectTracker()
        let first = CGRect(x: 0.08, y: 0.30, width: 0.18, height: 0.24)
        let next = CGRect(x: 0.70, y: 0.28, width: 0.18, height: 0.24)
        _ = tracker.update(candidate: first, at: 0)
        _ = tracker.update(candidate: next, at: 0.16)
        let held = try XCTUnwrap(tracker.update(candidate: next, at: 0.32))
        assertRect(held.subject, equals: first)

        let transition = try XCTUnwrap(tracker.update(candidate: next, at: 0.48))
        XCTAssertGreaterThan(transition.subject.minX, first.minX)
        XCTAssertLessThan(transition.subject.minX, next.minX)
        XCTAssertFalse(transition.isReliable)

        let continued = try XCTUnwrap(tracker.update(candidate: next, at: 0.64))
        XCTAssertGreaterThan(continued.subject.minX, transition.subject.minX)
        XCTAssertLessThan(continued.subject.minX, next.minX)
    }

    private func assertRect(_ actual: CGRect, equals expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.000_001, file: file, line: line)
    }
}
