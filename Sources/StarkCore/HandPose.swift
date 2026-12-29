import CoreGraphics
import Foundation

public enum Joint: String, CaseIterable, Sendable {
    case wrist
    case thumbCMC, thumbMP, thumbIP, thumbTip
    case indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip
    case ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip
}

/// Confidence-filtered coordinates in the mirrored preview, normalized to the
/// unit square, with origin at top left. Scale x by aspectRatio for distances.
public struct HandPose: Sendable {
    public let points: [Joint: CGPoint]
    public let aspectRatio: Double

    public init(points: [Joint: CGPoint], aspectRatio: Double = 16.0 / 9.0) {
        self.points = points
        self.aspectRatio = aspectRatio
    }
}

public enum Gesture: String, Sendable {
    case idle, pointing, pinching, dragging, scrolling, zooming, swiping
}

public enum Command: Equatable, Sendable {
    case move(CGPoint), click, doubleClick, rightClick, dragStart, drag(CGPoint), dragEnd
    case scroll(dx: Int, dy: Int)
    case zoomIn, zoomOut, back, forward
    case system(SystemAction)
}

/// A closed set. No scripts, URLs or arbitrary key combinations can be loaded.
public enum SystemAction: String, CaseIterable, Codable, Sendable {
    case missionControl, previousSpace, nextSpace, nextApp, previousApp
    case previousSlide, nextSlide, playPause, previousTrack, nextTrack
    case volumeDown, volumeUp, mute, brightnessDown, brightnessUp
}
