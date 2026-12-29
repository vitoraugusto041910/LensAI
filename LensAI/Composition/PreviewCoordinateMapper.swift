import CoreGraphics
import ImageIO

/// Converts a Vision rectangle into the full-screen coordinate space used by the preview.
/// Vision supplies normalized, lower-left-origin coordinates after applying its image orientation.
/// The preview uses resizeAspectFill, which crops the oriented source around its center.
public enum PreviewCoordinateMapper {
    public static func mapVisionRect(
        _ visionRect: CGRect,
        pixelBufferSize: CGSize,
        orientation: CGImagePropertyOrientation,
        isMirrored: Bool,
        viewportSize: CGSize
    ) -> CGRect? {
        guard pixelBufferSize.width.isFinite, pixelBufferSize.height.isFinite,
              viewportSize.width.isFinite, viewportSize.height.isFinite,
              pixelBufferSize.width > 0, pixelBufferSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0,
              visionRect.origin.x.isFinite, visionRect.origin.y.isFinite,
              visionRect.width.isFinite, visionRect.height.isFinite,
              visionRect.width > 0, visionRect.height > 0 else { return nil }

        let swapsDimensions: Bool
        switch orientation {
        case .left, .leftMirrored, .right, .rightMirrored: swapsDimensions = true
        default: swapsDimensions = false
        }
        let orientedSize = swapsDimensions
            ? CGSize(width: pixelBufferSize.height, height: pixelBufferSize.width)
            : pixelBufferSize
        let sourceAspect = orientedSize.width / orientedSize.height
        let viewportAspect = viewportSize.width / viewportSize.height
        guard sourceAspect.isFinite, viewportAspect.isFinite, sourceAspect > 0, viewportAspect > 0 else { return nil }

        // Vision's origin is bottom-left; CSS uses top-left. Mirroring is applied in the
        // oriented display space, matching the explicitly mirrored AVCapture preview layer.
        var rect = CGRect(
            x: visionRect.minX,
            y: 1 - visionRect.maxY,
            width: visionRect.width,
            height: visionRect.height
        )
        if isMirrored { rect.origin.x = 1 - rect.maxX }

        let visibleSourceRect: CGRect
        if sourceAspect > viewportAspect {
            let visibleWidth = viewportAspect / sourceAspect
            visibleSourceRect = CGRect(x: (1 - visibleWidth) / 2, y: 0, width: visibleWidth, height: 1)
        } else {
            let visibleHeight = sourceAspect / viewportAspect
            visibleSourceRect = CGRect(x: 0, y: (1 - visibleHeight) / 2, width: 1, height: visibleHeight)
        }

        let mapped = CGRect(
            x: (rect.minX - visibleSourceRect.minX) / visibleSourceRect.width,
            y: (rect.minY - visibleSourceRect.minY) / visibleSourceRect.height,
            width: rect.width / visibleSourceRect.width,
            height: rect.height / visibleSourceRect.height
        )
        let clipped = mapped.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return nil }
        return clipped
    }
}
