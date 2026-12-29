import AppKit
import CoreVideo
import StarkCore
import XCTest
@testable import StarkSolutions

final class CameraPipelineTests: XCTestCase {
    func testVisionAndPreviewShareMirroredCoordinates() throws {
        // Four plain color quadrants, with red only in the upper left of the raw buffer.
        let width = 640
        let height = 360
        var result: CVPixelBuffer?
        let options = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, options, &result)
        let buffer = try XCTUnwrap(result)
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt32.self)
            for x in 0..<width {
                row[x] = y < height / 2
                    ? (x < width / 2 ? 0xffff0000 : 0xff0000ff)
                    : (x < width / 2 ? 0xff00ff00 : 0xff000000)
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])

        let analyzer = HandAnalyzer()
        let hidden = try analyzer.analyze(buffer, at: 1.2, drawPreview: false)
        XCTAssertNil(hidden.preview)
        XCTAssertEqual(hidden.timestamp, 1.2)
        let frame = try analyzer.analyze(buffer, at: 1.25)
        let image = try XCTUnwrap(frame.preview)
        XCTAssertTrue(image === buffer)
        XCTAssertNil(frame.pose)
        XCTAssertFalse(frame.multipleHands)
        XCTAssertEqual(frame.timestamp, 1.25)
        XCTAssertEqual(CVPixelBufferGetWidth(image), width)
        XCTAssertEqual(CVPixelBufferGetHeight(image), height)
        let point = try XCTUnwrap(HandAnalyzer.previewPoint(CGPoint(x: 0.25, y: 0.75), confidence: 0.9))
        XCTAssertEqual(point, CGPoint(x: 0.75, y: 0.25))
        // The display layer performs the only horizontal flip. Verify that
        // Vision's mirrored point corresponds to the original red pixel.
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(image))
        let offset = Int(point.y * CGFloat(height)) * stride + Int((1 - point.x) * CGFloat(width)) * 4
        XCTAssertEqual(pixels.load(fromByteOffset: offset, as: UInt32.self), 0xffff0000)
    }

    func testUncertainOrOutOfFrameLandmarksAreOmitted() {
        XCTAssertNil(HandAnalyzer.previewPoint(.zero, confidence: 0.15))
        XCTAssertNil(HandAnalyzer.previewPoint(CGPoint(x: -0.01, y: 0.5), confidence: 0.99))
        XCTAssertNil(HandAnalyzer.previewPoint(CGPoint(x: 0.5, y: 1.01), confidence: 0.99))
        XCTAssertNil(HandAnalyzer.previewPoint(CGPoint(x: CGFloat.nan, y: 0.5), confidence: 0.99))
        XCTAssertEqual(HandAnalyzer.previewPoint(.zero, confidence: 1), CGPoint(x: 1, y: 1))
    }

    func testTwoHandsCannotExposeAControlPose() throws {
        let pose = HandPose(points: [.wrist: .zero])
        let one = CameraFrame(preview: nil, pose: pose, multipleHands: false, timestamp: 1)
        let two = CameraFrame(preview: nil, pose: pose, multipleHands: true, timestamp: 2)
        XCTAssertNotNil(one.pose)
        XCTAssertNil(two.pose)
        XCTAssertTrue(two.multipleHands)
    }

    func testPrivateBuffersGetASharedSurfaceWithoutChangingAspectOrResolution() throws {
        var result: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, 1280, 720, kCVPixelFormatType_32BGRA, nil, &result)
        XCTAssertEqual(status, kCVReturnSuccess)
        let buffer = try XCTUnwrap(result)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer)!, 128, CVPixelBufferGetBytesPerRow(buffer) * 720)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let frame = try HandAnalyzer().analyze(buffer, at: 2.0)
        let preview = try XCTUnwrap(frame.preview)
        XCTAssertNotNil(CVPixelBufferGetIOSurface(preview))
        XCTAssertEqual(CVPixelBufferGetWidth(preview), 1280)
        XCTAssertEqual(CVPixelBufferGetHeight(preview), 720)
        XCTAssertNil(frame.pose)
    }
}

extension CameraPipelineTests {
    func testSoftwareMeterUsesYUVAndHysteresisWithoutCameraAccess() throws {
        var result: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &result)
        XCTAssertEqual(status, kCVReturnSuccess)
        let buffer = try XCTUnwrap(result)
        func setLevel(_ value: Int32) throws {
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            for plane in 0...1 {
                let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(buffer, plane))
                let count = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane)
                memset(bytes, plane == 0 ? value : 128, count)
            }
        }
        try setLevel(42)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .normal), .dark)
        let analyzer = HandAnalyzer()
        let dim = try analyzer.analyze(buffer, at: 1, drawPreview: false)
        XCTAssertEqual(dim.lighting, .dark)
        XCTAssertNil(dim.preview)
        try setLevel(69)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .dark), .dark)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .normal), .normal)
        try setLevel(220)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .normal), .bright)
        let bright = try analyzer.analyze(buffer, at: 1.6)
        XCTAssertEqual(bright.lighting, .bright)
        XCTAssertNotNil(bright.preview)
        try setLevel(112)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .bright), .normal)
    }

    func testNormalYUVIsSharedAndDimAndBrightFramesUseCorrectedSurfaces() throws {
        var pixel: CVPixelBuffer?
        let options = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, options, &pixel)
        let input = try XCTUnwrap(pixel)
        let analyzer = HandAnalyzer()
        func deliver(_ luma: Int32, _ time: Double) throws -> CVPixelBuffer {
            CVPixelBufferLockBaseAddress(input, [])
            for plane in 0...1 {
                let bytes = CVPixelBufferGetBaseAddressOfPlane(input, plane)!
                memset(bytes, plane == 0 ? luma : 128,
                       CVPixelBufferGetBytesPerRowOfPlane(input, plane) * CVPixelBufferGetHeightOfPlane(input, plane))
            }
            CVPixelBufferUnlockBaseAddress(input, [])
            let frame = try analyzer.analyze(input, at: time)
            return try XCTUnwrap(frame.preview)
        }
        func channel(_ frame: CVPixelBuffer) throws -> UInt8 {
            XCTAssertFalse(frame === input)
            XCTAssertNotNil(CVPixelBufferGetIOSurface(frame))
            XCTAssertEqual(CVPixelBufferGetPixelFormatType(frame), kCVPixelFormatType_32BGRA)
            CVPixelBufferLockBaseAddress(frame, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
            return try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).load(as: UInt8.self)
        }
        XCTAssertTrue(try deliver(128, 1) === input)
        // Video-range 60 and 220 correspond to full-range gray 51 and 238.
        XCTAssertGreaterThan(try channel(deliver(60, 2)), 51)
        XCTAssertLessThan(try channel(deliver(220, 3)), 238)
        XCTAssertTrue(try deliver(128, 4) === input)
    }

    func testAllocationFailureKeepsVisionRunningAndDirectFramesRetireThePool() throws {
        var pools: [CVPixelBufferPool] = []
        let surfaces = PreviewSurfaces { pool, options, result in
            pools.append(pool)
            if pools.count == 1 { return kCVReturnAllocationFailed }
            return CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, options, &result)
        }
        let analyzer = HandAnalyzer(surfaces: surfaces)
        var pixel: CVPixelBuffer?
        let options = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, options, &pixel)
        let buffer = try XCTUnwrap(pixel)
        func deliver(_ gray: Int32, _ time: Double) throws -> CameraFrame {
            CVPixelBufferLockBaseAddress(buffer, [])
            memset(CVPixelBufferGetBaseAddress(buffer)!, gray, CVPixelBufferGetBytesPerRow(buffer) * 180)
            CVPixelBufferUnlockBaseAddress(buffer, [])
            return try analyzer.analyze(buffer, at: time)
        }
        let dropped = try deliver(32, 1)
        XCTAssertNil(dropped.preview)
        XCTAssertEqual(dropped.lighting, .dark)
        XCTAssertEqual(dropped.timestamp, 1)
        XCTAssertNotNil(try deliver(32, 2).preview)
        XCTAssertNotNil(try deliver(32, 3).preview)
        XCTAssertTrue(try deliver(128, 4).preview === buffer)
        XCTAssertNotNil(try deliver(32, 5).preview)
        guard pools.count == 4 else { return XCTFail("Unexpected number of allocations") }
        XCTAssertFalse(pools[0] === pools[1])
        XCTAssertTrue(pools[1] === pools[2])
        XCTAssertFalse(pools[2] === pools[3])
    }

    func testSlowViewerDropsPreviewsWithoutBlockingAnalysisAndRecovers() throws {
        var pixel: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &pixel)
        let buffer = try XCTUnwrap(pixel)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer)!, 32, CVPixelBufferGetBytesPerRow(buffer) * 180)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let analyzer = HandAnalyzer()
        var held = try (0..<4).map { index in
            try autoreleasepool { try XCTUnwrap(analyzer.analyze(buffer, at: Double(index)).preview) }
        }
        let fifth = try analyzer.analyze(buffer, at: 4)
        XCTAssertNil(fifth.preview)
        XCTAssertEqual(fifth.timestamp, 4)
        XCTAssertEqual(fifth.lighting, .dark)
        held.removeAll()
        XCTAssertNotNil(try analyzer.analyze(buffer, at: 5).preview)
        analyzer.discardSurfaces()
        XCTAssertNil(try analyzer.analyze(buffer, at: 6, drawPreview: false).preview)
    }
}
