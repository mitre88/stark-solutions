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
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &result)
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
        XCTAssertNil(hidden.image)
        XCTAssertEqual(hidden.timestamp, 1.2)
        let frame = try analyzer.analyze(buffer, at: 1.25)
        let image = try XCTUnwrap(frame.image)
        XCTAssertNil(frame.pose)
        XCTAssertFalse(frame.multipleHands)
        XCTAssertEqual(frame.timestamp, 1.25)
        XCTAssertEqual(image.width, width)
        XCTAssertEqual(image.height, height)
        let point = try XCTUnwrap(HandAnalyzer.previewPoint(CGPoint(x: 0.25, y: 0.75), confidence: 0.9))
        XCTAssertEqual(point, CGPoint(x: 0.75, y: 0.25))
        let preview = NSBitmapImageRep(cgImage: image)
        let color = try XCTUnwrap(preview.colorAt(x: Int(point.x * CGFloat(width)), y: Int(point.y * CGFloat(height)))?
            .usingColorSpace(.sRGB))
        XCTAssertGreaterThan(color.redComponent, 0.95)
        XCTAssertLessThan(color.greenComponent, 0.05)
        XCTAssertLessThan(color.blueComponent, 0.05)
    }

    func testUncertainOrOutOfFrameLandmarksAreOmitted() {
        XCTAssertNil(HandAnalyzer.previewPoint(.zero, confidence: 0.15))
        XCTAssertNil(HandAnalyzer.previewPoint(CGPoint(x: -0.01, y: 0.5), confidence: 0.99))
        XCTAssertNil(HandAnalyzer.previewPoint(CGPoint(x: 0.5, y: 1.01), confidence: 0.99))
        XCTAssertNil(HandAnalyzer.previewPoint(CGPoint(x: CGFloat.nan, y: 0.5), confidence: 0.99))
        XCTAssertEqual(HandAnalyzer.previewPoint(.zero, confidence: 1), CGPoint(x: 1, y: 1))
    }

    func testTwoHandsCannotExposeAControlPose() throws {
        let image = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
                                           bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage())
        let pose = HandPose(points: [.wrist: .zero])
        let one = CameraFrame(image: image, pose: pose, multipleHands: false, timestamp: 1)
        let two = CameraFrame(image: image, pose: pose, multipleHands: true, timestamp: 2)
        XCTAssertNotNil(one.pose)
        XCTAssertNil(two.pose)
        XCTAssertTrue(two.multipleHands)
    }

    func testPreviewUsesReducedResolutionAndRetainsAspectRatio() throws {
        var result: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, 1280, 720, kCVPixelFormatType_32BGRA, nil, &result)
        XCTAssertEqual(status, kCVReturnSuccess)
        let buffer = try XCTUnwrap(result)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer)!, 0, CVPixelBufferGetBytesPerRow(buffer) * 720)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let frame = try HandAnalyzer().analyze(buffer, at: 2.0)
        XCTAssertEqual(frame.image?.width, 960)
        XCTAssertEqual(frame.image?.height, 540)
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
        XCTAssertNil(dim.image)
        try setLevel(69)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .dark), .dark)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .normal), .normal)
        try setLevel(220)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .normal), .bright)
        let bright = try analyzer.analyze(buffer, at: 1.6)
        XCTAssertEqual(bright.lighting, .bright)
        XCTAssertNotNil(bright.image)
        try setLevel(112)
        XCTAssertEqual(SceneLight.measure(buffer, previous: .bright), .normal)
    }
}
