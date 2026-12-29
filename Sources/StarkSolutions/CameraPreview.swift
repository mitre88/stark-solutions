import AppKit
import CoreVideo
import SwiftUI

/// Fits a camera image and its landmarks in one shared rectangle. The overlay
/// receives coordinates that are already mirrored, so only the video flips.
struct CameraViewport<Overlay: View>: View {
    let buffer: CVPixelBuffer
    let timestamp: TimeInterval
    @ViewBuilder var overlay: Overlay

    var body: some View {
        CameraPreview(buffer: buffer, timestamp: timestamp)
            .aspectRatio(CGFloat(CVPixelBufferGetWidth(buffer)) / CGFloat(max(1, CVPixelBufferGetHeight(buffer))),
                         contentMode: .fit)
            .overlay { overlay }
    }
}

/// Hands an upright, unmirrored pixel buffer straight to the window server.
/// The buffer must be backed by an IOSurface, as camera output already is.
struct CameraPreview: NSViewRepresentable {
    let buffer: CVPixelBuffer?
    let timestamp: TimeInterval

    func makeNSView(context: Context) -> CameraPreviewView { CameraPreviewView() }

    func updateNSView(_ view: CameraPreviewView, context: Context) {
        view.show(buffer, at: timestamp)
    }

    static func dismantleNSView(_ view: CameraPreviewView, coordinator: ()) {
        view.clear()
    }
}

/// Core Animation composites the IOSurface on the GPU, without a copy or a
/// queue. A new frame replaces the last one in the same transaction as its landmarks.
final class CameraPreviewView: NSView {
    let video = CALayer()
    private(set) var presented = 0
    // Holding the buffer keeps its pool from recycling the image on screen.
    // Pools do recycle addresses, so the capture time identifies a frame.
    private var shown: (buffer: CVPixelBuffer, timestamp: TimeInterval)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // SwiftUI already fits this view to the image proportions.
        video.contentsGravity = .resize
        layer?.addSublayer(video)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Repeated calls for the same frame, such as unrelated UI updates, do nothing.
    /// Without a usable image the view goes blank until the next valid frame.
    func show(_ buffer: CVPixelBuffer?, at timestamp: TimeInterval) {
        guard let buffer, !isHiddenOrHasHiddenAncestor,
              let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return clear() }
        guard shown?.timestamp != timestamp else { return }
        withoutAnimation { video.contents = surface }
        shown = (buffer, timestamp)
        presented += 1
    }

    func clear() {
        guard shown != nil else { return }
        withoutAnimation { video.contents = nil }
        shown = nil
    }

    override func layout() {
        super.layout()
        // AppKit owns the backing layer's transform. Mirror the sublayer instead,
        // through bounds and position because frame is undefined once transformed.
        withoutAnimation {
            video.bounds = CGRect(origin: .zero, size: bounds.size)
            video.position = CGPoint(x: bounds.midX, y: bounds.midY)
            video.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        clear()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // SwiftUI updates a new view before attaching it, so only leaving clears.
        if window == nil { clear() }
    }

    // The preview is decorative, as the image it replaces was.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
