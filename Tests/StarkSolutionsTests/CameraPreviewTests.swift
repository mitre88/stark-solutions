import CoreVideo
import Metal
import SwiftUI
import XCTest
@testable import StarkSolutions

/// Synthetic images only. CARenderer composites the real layer tree on the GPU,
/// so these checks need neither the camera nor screen recording permission.
@MainActor
final class CameraPreviewTests: XCTestCase {
    func testVideoIsMirroredUprightAndAlignedAtEverySize() throws {
        let sources = [(kCVPixelFormatType_32BGRA, 640, 360), (kCVPixelFormatType_32BGRA, 640, 480),
                       (kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, 640, 360)]
        for (format, width, height) in sources {
            let pool = try Pool(width: width, height: height, format: format)
            for size in [CGSize(width: 136, height: 77), CGSize(width: 520, height: 300), CGSize(width: 200, height: 320)] {
                let buffer = try pool.quadrants()
                // The marker covers the raw upper left quadrant's mirrored center.
                let content = ZStack {
                    Color.black
                    CameraViewport(buffer: buffer, timestamp: 1) {
                        GeometryReader { area in
                            Color.white.frame(width: 6, height: 6)
                                .position(x: area.size.width * 0.75, y: area.size.height * 0.25)
                        }
                    }
                }
                let stage = try Stage(content.frame(width: size.width, height: size.height), size: size)
                defer { stage.close() }
                let scale = min(size.width / CGFloat(width), size.height / CGFloat(height))
                let fitted = CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
                let image = CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
                                   width: fitted.width, height: fitted.height)
                func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: image.minX + image.width * x, y: image.minY + image.height * y)
                }
                let label = "\(width)×\(height), \(format), \(size)"
                XCTAssertTrue(stage.wait { $0.color(at(0.9, 0.1)) == .red }, "red belongs upper right, \(label)")
                XCTAssertEqual(stage.color(at(0.1, 0.1)), .blue, label)
                XCTAssertEqual(stage.color(at(0.9, 0.9)), .green, label)
                XCTAssertEqual(stage.color(at(0.1, 0.9)), .yellow, label)
                XCTAssertEqual(stage.color(at(0.75, 0.25)), .white, "landmark, \(label)")
                // Every fitted edge: colored just inside, letterboxed just outside.
                XCTAssertEqual(stage.color(CGPoint(x: image.minX + 3, y: image.minY + 3)), .blue, label)
                XCTAssertEqual(stage.color(CGPoint(x: image.maxX - 3, y: image.maxY - 3)), .green, label)
                if image.minX > 4 {
                    XCTAssertEqual(stage.color(CGPoint(x: image.minX - 3, y: size.height / 2 + 9)), .black, label)
                    XCTAssertEqual(stage.color(CGPoint(x: image.maxX + 3, y: size.height / 2 + 9)), .black, label)
                }
                if image.minY > 4 {
                    XCTAssertEqual(stage.color(CGPoint(x: size.width / 2 + 9, y: image.minY - 3)), .black, label)
                    XCTAssertEqual(stage.color(CGPoint(x: size.width / 2 + 9, y: image.maxY + 3)), .black, label)
                }
            }
        }
    }

    func testThumbnailKeepsItsRoundedCorners() throws {
        let size = CGSize(width: 136, height: 77)
        let buffer = try Pool().quadrants()
        let content = ZStack {
            Color.white
            CameraViewport(buffer: buffer, timestamp: 1) { EmptyView() }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        let stage = try Stage(content.frame(width: size.width, height: size.height), size: size)
        defer { stage.close() }
        XCTAssertTrue(stage.wait { $0.color(CGPoint(x: 10, y: 10)) == .blue })
        for point in [CGPoint(x: 1, y: 1), CGPoint(x: 134, y: 1), CGPoint(x: 1, y: 75), CGPoint(x: 134, y: 75)] {
            XCTAssertEqual(stage.color(point), .white, "corner \(point)")
        }
        // The straight edges still reach the border.
        XCTAssertEqual(stage.color(CGPoint(x: 1, y: 25)), .blue)
        XCTAssertEqual(stage.color(CGPoint(x: 134, y: 25)), .red)
    }

    func testInterfaceUpdatesDoNotPresentTheSameFrameAgain() throws {
        let pool = try Pool()
        let model = Model()
        model.buffer = try pool.quadrants()
        let stage = try Stage(Host(model: model), size: CGSize(width: 320, height: 180))
        defer { stage.close() }
        XCTAssertTrue(stage.wait { $0.preview?.presented == 1 })
        let view = try XCTUnwrap(stage.preview)
        for index in 1...10 {
            model.unrelated = index
            stage.spin(0.01)
        }
        stage.window.setContentSize(NSSize(width: 160, height: 90))
        stage.spin(0.05)
        XCTAssertEqual(view.presented, 1)
        XCTAssertEqual(view.video.bounds.size, view.bounds.size)
        // SwiftUI also skips unchanged input, so ask the view directly as well.
        view.show(try pool.quadrants(), at: model.timestamp)
        XCTAssertEqual(view.presented, 1)
        model.timestamp = 2
        XCTAssertTrue(stage.wait { _ in view.presented == 2 })
    }

    func testCaptureBuffersDoNotAccumulateAndAreReleased() throws {
        let pool = try Pool()
        let model = Model()
        let stage = try Stage(Host(model: model), size: CGSize(width: 320, height: 180))
        defer { stage.close() }
        func play(_ frames: Int) throws {
            for _ in 0..<frames {
                try autoreleasepool { model.buffer = try pool.quadrants() }
                model.timestamp += 1
                stage.spin(0.02)
            }
        }
        try play(40)
        let view = try XCTUnwrap(stage.preview)
        XCTAssertGreaterThan(view.presented, 20)
        XCTAssertLessThanOrEqual(pool.inUse, 3)

        model.buffer = nil
        XCTAssertTrue(stage.wait { _ in pool.inUse == 0 }, "nil keeps \(pool.inUse) buffers")
        XCTAssertNil(stage.preview)
        XCTAssertNil(view.video.contents)

        try play(3)
        XCTAssertTrue(stage.wait { $0.color(CGPoint(x: 300, y: 20)) == .red })
        model.visible = false
        model.buffer = nil
        XCTAssertTrue(stage.wait { _ in pool.inUse == 0 }, "unmounting keeps \(pool.inUse) buffers")
    }

    func testHidingAndLeavingTheWindowClearWhileShowingResumes() throws {
        let pool = try Pool()
        let parent = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        let view = CameraPreviewView(frame: parent.bounds)
        parent.addSubview(view)
        let stage = try Stage(parent, size: parent.frame.size)
        defer { stage.close() }
        func show(_ time: TimeInterval) throws { try autoreleasepool { view.show(try pool.quadrants(), at: time) } }

        try show(1)
        XCTAssertTrue(stage.wait { $0.color(CGPoint(x: 300, y: 20)) == .red })
        parent.isHidden = true
        XCTAssertNil(view.video.contents)
        try show(2)
        XCTAssertNil(view.video.contents, "a hidden view must not take frames")
        XCTAssertTrue(stage.wait { _ in pool.inUse == 0 })

        parent.isHidden = false
        try show(2)
        XCTAssertTrue(stage.wait { $0.color(CGPoint(x: 300, y: 20)) == .red })
        view.removeFromSuperview()
        XCTAssertNil(view.video.contents)
        XCTAssertTrue(stage.wait { _ in pool.inUse == 0 })
    }

    func testHidingTheAppOrWindowReleasesTheBufferWithoutAccumulating() throws {
        let pool = try Pool()
        let model = Model()
        let stage = try Stage(Host(model: model), size: CGSize(width: 320, height: 180))
        defer { stage.close() }
        let app = NSApplication.shared
        defer { app.unhideWithoutActivation() }
        for cycle in 0..<6 {
            weak var last: CVPixelBuffer?
            for _ in 0..<3 {
                try autoreleasepool {
                    let buffer = try pool.quadrants()
                    model.buffer = buffer
                    last = buffer
                }
                model.timestamp += 1
                stage.spin(0.02)
            }
            XCTAssertNotNil(last)
            let hidesApp = cycle.isMultiple(of: 2)
            if hidesApp { app.hide(nil) } else { stage.window.orderOut(nil) }
            XCTAssertTrue(stage.wait { _ in hidesApp ? app.isHidden : !stage.window.isVisible })
            // WindowMonitor drops the frame. SwiftUI must unmount without a visible window.
            model.buffer = nil
            XCTAssertTrue(stage.wait { _ in stage.preview == nil && last == nil }, "cycle \(cycle)")
            // The compositor may hold the one surface it last drew until it draws again.
            XCTAssertLessThanOrEqual(pool.inUse, 1, "cycle \(cycle)")
            if hidesApp { app.unhideWithoutActivation() } else { stage.window.orderFrontRegardless() }
            XCTAssertTrue(stage.wait { _ in pool.inUse == 0 }, "cycle \(cycle)")
        }
    }

    func testUnusableBufferClearsAndTheNextFrameRecovers() throws {
        let pool = try Pool()
        let view = CameraPreviewView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        let stage = try Stage(view, size: view.frame.size)
        defer { stage.close() }
        view.show(try pool.quadrants(), at: 1)
        XCTAssertTrue(stage.wait { $0.color(CGPoint(x: 300, y: 20)) == .red })

        // Without a shared surface there is nothing to composite. Never leave a stale image.
        var plain: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 36, kCVPixelFormatType_32BGRA, nil, &plain)
        view.show(try XCTUnwrap(plain), at: 2)
        XCTAssertNil(view.video.contents)
        XCTAssertTrue(stage.wait { $0.color(CGPoint(x: 300, y: 20)) != .red })
        XCTAssertEqual(view.presented, 1)

        view.show(try pool.quadrants(), at: 3)
        XCTAssertTrue(stage.wait { $0.color(CGPoint(x: 300, y: 20)) == .red })
        XCTAssertEqual(view.presented, 2)
    }
}

private final class Model: ObservableObject {
    @Published var buffer: CVPixelBuffer?
    @Published var timestamp: TimeInterval = 1
    @Published var unrelated = 0
    @Published var visible = true
}

private struct Host: View {
    @ObservedObject var model: Model

    var body: some View {
        ZStack {
            Color.black
            if model.visible, let buffer = model.buffer {
                CameraViewport(buffer: buffer, timestamp: model.timestamp) {
                    Color.clear.accessibilityLabel("\(model.unrelated)")
                }
            }
        }
    }
}

private enum Swatch { case red, green, blue, yellow, white, black, other }

/// Buffers still referenced by any client count against the pool's threshold.
private final class Pool {
    private let pool: CVPixelBufferPool
    private let width: Int
    private let height: Int
    private let format: OSType

    init(width: Int = 640, height: Int = 360, format: OSType = kCVPixelFormatType_32BGRA) throws {
        let pixels: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: format, kCVPixelBufferWidthKey: width,
                                       kCVPixelBufferHeightKey: height, kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, pixels as CFDictionary, &pool)
        self.pool = try XCTUnwrap(pool)
        (self.width, self.height, self.format) = (width, height, format)
    }

    var inUse: Int {
        autoreleasepool {
            let limit = 64
            var free: [CVPixelBuffer] = []
            while free.count < limit, let buffer = make(limit: limit) { free.append(buffer) }
            return limit - free.count
        }
    }

    private func make(limit: Int) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let options = [kCVPixelBufferPoolAllocationThresholdKey: limit] as CFDictionary
        CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, options, &buffer)
        return buffer
    }

    /// Raw layout, before mirroring: red and blue above, green and yellow below.
    func quadrants() throws -> CVPixelBuffer {
        let buffer = try XCTUnwrap(make(limit: 64))
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        func fill<T>(_ base: UnsafeMutableRawPointer?, _ stride: Int, _ width: Int, _ height: Int, _ values: [T]) throws {
            let base = try XCTUnwrap(base)
            for y in 0..<height {
                let row = base.advanced(by: y * stride).assumingMemoryBound(to: T.self)
                for x in 0..<width { row[x] = values[(y < height / 2 ? 0 : 2) + (x < width / 2 ? 0 : 1)] }
            }
        }
        if format == kCVPixelFormatType_32BGRA {
            try fill(CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer), width, height,
                     [0xffff0000, 0xff0000ff, 0xff00ff00, 0xffffff00] as [UInt32])
        } else {
            // BT.709 video range. Chroma pairs are little endian, so Cr is the high byte.
            CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
            try fill(CVPixelBufferGetBaseAddressOfPlane(buffer, 0), CVPixelBufferGetBytesPerRowOfPlane(buffer, 0),
                     width, height, [63, 32, 173, 219] as [UInt8])
            try fill(CVPixelBufferGetBaseAddressOfPlane(buffer, 1), CVPixelBufferGetBytesPerRowOfPlane(buffer, 1),
                     width / 2, height / 2, [0xf066, 0x76f0, 0x1a2a, 0x8a10] as [UInt16])
        }
        return buffer
    }
}

/// An offscreen window plus a Metal target to read its composited pixels.
@MainActor
private final class Stage {
    let window: NSWindow
    private let texture: MTLTexture
    private let queue: MTLCommandQueue
    private let size: CGSize

    convenience init<Content: View>(_ content: Content, size: CGSize) throws {
        try self.init(NSHostingView(rootView: content), size: size)
    }

    init(_ view: NSView, size: CGSize) throws {
        guard CGSessionCopyCurrentDictionary() != nil else { throw XCTSkip("There is no graphical session") }
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal is unavailable") }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(size.width),
                                                                  height: Int(size.height), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        queue = try XCTUnwrap(device.makeCommandQueue())
        self.size = size
        window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -4000, y: -4000), size: size),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        view.wantsLayer = true
        window.contentView = view
        window.orderFrontRegardless()
        spin(0.02)
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    var preview: CameraPreviewView? {
        func find(_ view: NSView?) -> CameraPreviewView? {
            (view as? CameraPreviewView) ?? view?.subviews.lazy.compactMap(find).first
        }
        return find(window.contentView)
    }

    func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    func wait(_ condition: (Stage) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        repeat {
            if autoreleasepool(invoking: { condition(self) }) { return true }
            spin(0.02)
        } while Date() < deadline
        return false
    }

    /// Takes a point measured from the upper left, like SwiftUI.
    func color(_ point: CGPoint) -> Swatch {
        // CARenderer caches the surfaces it drew and never erases its target.
        // Start clean each time so neither hides what the view itself releases.
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let commands = queue.makeCommandBuffer()
        commands?.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        commands?.commit()
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
        renderer.layer = window.contentView?.layer
        defer { renderer.layer = nil }
        renderer.bounds = CGRect(origin: .zero, size: size)
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        // The queue is serial: once an empty buffer completes, the drawing has too.
        let done = queue.makeCommandBuffer()
        // Discrete and Intel GPUs keep their own copy until it is synchronized.
        if texture.storageMode == .managed, let blit = done?.makeBlitCommandEncoder() {
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        done?.commit()
        done?.waitUntilCompleted()
        // The CARenderer target starts at the lower left.
        var pixel = [UInt8](repeating: 0, count: 4)
        let x = min(max(0, Int(point.x)), texture.width - 1)
        let y = min(max(0, texture.height - 1 - Int(point.y)), texture.height - 1)
        texture.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
        let on = pixel.prefix(3).map { $0 > 170 }, off = pixel.prefix(3).map { $0 < 85 }
        switch (on[2], on[1], on[0]) {
        case (true, false, false) where off[1] && off[0]: return .red
        case (false, true, false) where off[2] && off[0]: return .green
        case (false, false, true) where off[2] && off[1]: return .blue
        case (true, true, false) where off[0]: return .yellow
        case (true, true, true): return .white
        case (false, false, false) where off.allSatisfy { $0 }: return .black
        default: return .other
        }
    }
}
