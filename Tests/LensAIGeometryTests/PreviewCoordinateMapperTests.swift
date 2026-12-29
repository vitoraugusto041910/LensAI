import CoreGraphics
import ImageIO
import XCTest
@testable import LensAIGeometry

final class PreviewCoordinateMapperTests: XCTestCase {
    func testPortraitAspectFillMapsTheVisibleCenterToTheViewportCenter() throws {
        let mapped = try XCTUnwrap(PreviewCoordinateMapper.mapVisionRect(
            CGRect(x: 0.41, y: 0.40, width: 0.18, height: 0.20),
            pixelBufferSize: CGSize(width: 1920, height: 1080),
            orientation: .right,
            isMirrored: false,
            viewportSize: CGSize(width: 390, height: 844)
        ))

        XCTAssertEqual(mapped.midX, 0.5, accuracy: 0.001)
        XCTAssertEqual(mapped.midY, 0.5, accuracy: 0.001)
        XCTAssertLessThan(mapped.width, 0.25)
    }

    func testLandscapeAspectFillCompensatesForVerticalCrop() throws {
        let mapped = try XCTUnwrap(PreviewCoordinateMapper.mapVisionRect(
            CGRect(x: 0.40, y: 0.41, width: 0.20, height: 0.18),
            pixelBufferSize: CGSize(width: 1080, height: 1920),
            orientation: .right,
            isMirrored: false,
            viewportSize: CGSize(width: 844, height: 390)
        ))

        XCTAssertEqual(mapped.midX, 0.5, accuracy: 0.001)
        XCTAssertEqual(mapped.midY, 0.5, accuracy: 0.001)
        XCTAssertGreaterThan(mapped.height, 0.20)
    }

    func testFrontCameraMirroringMovesTheBoxToTheOppositeSide() throws {
        let unmirrored = try XCTUnwrap(PreviewCoordinateMapper.mapVisionRect(
            CGRect(x: 0.10, y: 0.20, width: 0.15, height: 0.20),
            pixelBufferSize: CGSize(width: 1920, height: 1080),
            orientation: .up,
            isMirrored: false,
            viewportSize: CGSize(width: 1920, height: 1080)
        ))
        let mirrored = try XCTUnwrap(PreviewCoordinateMapper.mapVisionRect(
            CGRect(x: 0.10, y: 0.20, width: 0.15, height: 0.20),
            pixelBufferSize: CGSize(width: 1920, height: 1080),
            orientation: .up,
            isMirrored: true,
            viewportSize: CGSize(width: 1920, height: 1080)
        ))

        XCTAssertEqual(unmirrored.minX, 0.10, accuracy: 0.001)
        XCTAssertEqual(mirrored.minX, 0.75, accuracy: 0.001)
        XCTAssertEqual(mirrored.minY, unmirrored.minY, accuracy: 0.001)
    }

    func testClipsBoxesToTheVisibleAspectFillArea() throws {
        let mapped = try XCTUnwrap(PreviewCoordinateMapper.mapVisionRect(
            CGRect(x: 0, y: 0.30, width: 0.10, height: 0.20),
            pixelBufferSize: CGSize(width: 1920, height: 1080),
            orientation: .right,
            isMirrored: false,
            viewportSize: CGSize(width: 390, height: 844)
        ))

        XCTAssertEqual(mapped.minX, 0, accuracy: 0.001)
        XCTAssertGreaterThan(mapped.width, 0)
        XCTAssertLessThanOrEqual(mapped.maxX, 1)
    }

    func testRejectsInvalidDimensionsAndRectsOutsideThePreview() {
        XCTAssertNil(PreviewCoordinateMapper.mapVisionRect(
            CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
            pixelBufferSize: .zero,
            orientation: .up,
            isMirrored: false,
            viewportSize: CGSize(width: 100, height: 100)
        ))
        XCTAssertNil(PreviewCoordinateMapper.mapVisionRect(
            CGRect(x: 1.2, y: 0.1, width: 0.1, height: 0.2),
            pixelBufferSize: CGSize(width: 100, height: 100),
            orientation: .up,
            isMirrored: false,
            viewportSize: CGSize(width: 100, height: 100)
        ))
    }
}
