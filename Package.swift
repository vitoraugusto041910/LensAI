// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LensAIGeometry",
    platforms: [.macOS(.v13)],
    products: [.library(name: "LensAIGeometry", targets: ["LensAIGeometry"])],
    targets: [
        .target(
            name: "LensAIGeometry",
            path: "LensAI/Composition",
            sources: ["PreviewCoordinateMapper.swift", "TemporalSubjectTracker.swift", "CompositionEngine.swift"]
        ),
        .testTarget(
            name: "LensAIGeometryTests",
            dependencies: ["LensAIGeometry"],
            path: "Tests/LensAIGeometryTests"
        )
    ]
)
