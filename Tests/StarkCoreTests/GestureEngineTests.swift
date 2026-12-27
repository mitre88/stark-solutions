import XCTest
import StarkCore

final class GestureEngineTests: XCTestCase {
    private var engine = GestureEngine()

    // Synthetic wrist-relative joints in palm units, never camera frames.
    private func pose(_ fingers: Int = 1, gap: Double = 0.9, x: Double = 0, y: Double = 0,
                      palm: Double = 0.16, aspect: Double = 16.0 / 9.0) -> HandPose {
        func p(_ dx: Double, _ dy: Double) -> CGPoint {
            CGPoint(x: 0.5 + x + dx * palm / aspect, y: 0.6 + y - dy * palm)
        }
        let indexHeight = gap <= 0.44 ? 1.3 : 2.0
        return HandPose(points: [
            .wrist: p(0, 0), .middleMCP: p(0, 1),
            .thumbTip: p(-gap, indexHeight), .indexTip: p(0, indexHeight), .indexPIP: p(0, 1.5),
            .middleTip: p(0.25, fingers >= 2 ? 2.1 : 0.9), .middlePIP: p(0.25, 1.5),
            .ringTip: p(0.45, fingers >= 3 ? 2 : 0.8), .ringPIP: p(0.45, 1.4),
            .littleTip: p(0.65, fingers >= 4 ? 1.6 : 0.7), .littlePIP: p(0.65, 1.2)
        ], aspectRatio: aspect)
    }

    @discardableResult
    private func settle(_ hand: HandPose, at time: TimeInterval = 0) -> [Command] {
        XCTAssertEqual(engine.update(hand, at: time), [])
        XCTAssertEqual(engine.update(hand, at: time + 0.05), [])
        return engine.update(hand, at: time + 0.11)
    }

    private func beginDrag() {
        settle(pose())
        XCTAssertEqual(engine.update(pose(gap: 0.16), at: 0.17), [])
        XCTAssertEqual(engine.update(pose(gap: 0.16), at: 0.35), [])
        XCTAssertEqual(engine.update(pose(gap: 0.16), at: 0.55), [.dragStart])
        XCTAssertEqual(engine.gesture, .dragging)
    }

    func testPointingDwellJitterAndSmoothing() {
        guard case let .move(initial) = settle(pose()).first else { return XCTFail("Expected a move") }
        XCTAssertEqual(initial.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(engine.update(pose(x: 0.001), at: 0.15), [])
        guard case let .move(next) = engine.update(pose(x: 0.1), at: 0.18).first else {
            return XCTFail("Expected a second move")
        }
        XCTAssertGreaterThan(next.x, initial.x)
        XCTAssertLessThan(next.x, initial.x + 0.1 / 0.62)
    }

    func testCameraMarginsReachScreenEdges() {
        XCTAssertEqual(settle(pose(x: -0.32, y: -0.17)), [.move(.zero)])
        engine = GestureEngine()
        XCTAssertEqual(settle(pose(x: 0.32, y: 0.37, palm: 0.08)), [.move(CGPoint(x: 1, y: 1))])
    }

    func testLargeHandReachesBottomWhileWristIsStillVisible() throws {
        let hand = pose(y: 0.35, palm: 0.20)
        guard case let .move(point) = settle(hand).first else { return XCTFail("Expected a move") }
        XCTAssertEqual(point.y, 1)
        XCTAssertLessThan(try XCTUnwrap(hand.points[.wrist]).y, 1)
    }

    func testPartiallyClosedHandCannotStayArmedIndefinitely() {
        settle(pose())
        _ = engine.update(pose(gap: 0.39), at: 0.22)
        _ = engine.update(pose(gap: 0.39), at: 0.34)
        XCTAssertEqual(engine.update(pose(gap: 0.18), at: 0.45), [])
        XCTAssertEqual(engine.gesture, .idle)
    }

    func testClickIsArmedByPointingAndConfirmedOnRelease() {
        settle(pose())
        XCTAssertEqual(engine.update(pose(gap: 0.21), at: 0.16), [])
        XCTAssertEqual(engine.gesture, .pinching)
        XCTAssertEqual(engine.update(pose(gap: 0.33), at: 0.21), []) // hysteresis
        XCTAssertEqual(engine.update(pose(), at: 0.27), [.click])
        XCTAssertEqual(engine.update(pose(), at: 0.32), [])
    }

    func testAlreadyPinchedAndOneFrameNoiseCannotClick() {
        XCTAssertEqual(settle(pose(gap: 0.15)), [])
        settle(pose(), at: 0.16)
        XCTAssertEqual(engine.update(pose(gap: 0.14), at: 0.3), [])
        XCTAssertEqual(engine.update(pose(), at: 0.35), [])
    }

    func testDragFollowsPalmReleasesOnceAndNeverClicks() {
        beginDrag()
        guard case let .drag(point) = engine.update(pose(gap: 0.15, x: 0.04), at: 0.60).first else {
            return XCTFail("Expected drag")
        }
        XCTAssertGreaterThan(point.x, 0.5)
        XCTAssertEqual(engine.update(pose(x: 0.04), at: 0.66), [.dragEnd])
        XCTAssertEqual(engine.reset(), [])
    }

    func testMovingPinchTransitionsToDragBeforeTimeout() {
        settle(pose())
        XCTAssertEqual(engine.update(pose(gap: 0.16), at: 0.17), [])
        let actions = engine.update(pose(gap: 0.16, x: -0.04), at: 0.30)
        XCTAssertEqual(actions.first, .dragStart)
        XCTAssertEqual(actions.count, 2)
        XCTAssertEqual(engine.reset(), [.dragEnd])
        XCTAssertEqual(engine.reset(), [])
    }

    func testLossBadClockMalformedJointsAndPoseSwitchAllReleaseDrag() {
        var missing = pose().points
        missing[.ringTip] = nil
        var bad = pose().points
        bad[.wrist] = CGPoint(x: CGFloat.nan, y: 0.1)
        let invalid: [(HandPose?, TimeInterval)] = [
            (nil, 0.6), (HandPose(points: missing), 0.6), (HandPose(points: bad), 0.6),
            (HandPose(points: pose().points, aspectRatio: .infinity), 0.6),
            (pose(x: -0.7), 0.6), (pose(palm: 0.01), 0.6), (pose(2), 0.6),
            (pose(), 0.55), (pose(), 0.48), (pose(), 0.9), (pose(), .nan)
        ]
        for (hand, time) in invalid {
            engine = GestureEngine()
            beginDrag()
            XCTAssertEqual(engine.update(hand, at: time), [.dragEnd])
            XCTAssertEqual(engine.gesture, .idle)
            XCTAssertEqual(engine.reset(), [])
        }
    }

    func testInterruptedShortPinchDoesNotClick() {
        settle(pose())
        _ = engine.update(pose(gap: 0.15), at: 0.17)
        _ = engine.update(pose(gap: 0.15), at: 0.2)
        XCTAssertEqual(engine.update(nil, at: 0.25), [])
        XCTAssertEqual(engine.update(pose(), at: 0.3), [])
    }

    func testScrollIgnoresJitterFollowsAxesAndCapsSpikes() {
        XCTAssertEqual(settle(pose(2)), [])
        XCTAssertEqual(engine.update(pose(2, x: 0.003, y: 0.002), at: 0.15), [])
        guard case let .scroll(dx, dy) = engine.update(pose(2, x: 0.02, y: -0.03), at: 0.2).first else {
            return XCTFail("Expected scrolling")
        }
        XCTAssertGreaterThan(dx, 0)
        XCTAssertGreaterThan(dy, 0)
        XCTAssertEqual(engine.update(pose(2, x: -0.1, y: 0.15), at: 0.25), [.scroll(dx: -110, dy: -110)])
    }

    func testSwipeIsHorizontalAndFiresOncePerPose() {
        settle(pose(3))
        XCTAssertEqual(engine.update(pose(3, x: 0.12, y: 0.13), at: 0.17), [])
        XCTAssertEqual(engine.update(pose(3, x: 0.12), at: 0.23), [.back])
        XCTAssertEqual(engine.update(pose(3, x: -0.15), at: 0.31), [])
        XCTAssertEqual(engine.update(pose(4), at: 0.35), [])
        settle(pose(3), at: 0.40)
        XCTAssertEqual(engine.update(pose(3, x: -0.12), at: 0.59), [.forward])
    }

    func testOpenPalmIsRestUntilDeliberateOKThenZoomBothWays() {
        XCTAssertEqual(settle(pose(4)), [])
        XCTAssertEqual(engine.gesture, .idle)
        XCTAssertEqual(settle(pose(4, gap: 0.18), at: 0.17), [])
        XCTAssertEqual(engine.gesture, .zooming)
        XCTAssertEqual(engine.update(pose(4, gap: 0.29), at: 0.32), [])
        XCTAssertEqual(engine.update(pose(4, gap: 0.51), at: 0.36), [.zoomIn])
        XCTAssertEqual(engine.update(pose(4, gap: 0.82), at: 0.41), [])
        XCTAssertEqual(engine.update(pose(4, gap: 0.82), at: 0.52), [.zoomIn])
        XCTAssertEqual(engine.update(pose(4, gap: 0.20), at: 0.67), [.zoomOut])
    }

    func testPinchDistancesNormalizedForCameraGeometryAndHandSize() {
        for (palm, aspect) in [(0.09, 1.0), (0.20, 2.0), (0.12, 4.0 / 3.0)] {
            engine = GestureEngine()
            let open = pose(palm: palm, aspect: aspect)
            let closed = pose(gap: 0.23, palm: palm, aspect: aspect)
            settle(open)
            _ = engine.update(closed, at: 0.17)
            _ = engine.update(closed, at: 0.23)
            XCTAssertEqual(engine.update(open, at: 0.28), [.click])
        }
    }
}
