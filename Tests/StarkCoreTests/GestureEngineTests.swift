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

    func testShortPinchesSurviveFramePhaseWithoutTurningHoldsIntoClicks() {
        let open = pose(), closed = pose(gap: 0.16)
        for fps in [12, 15, 20, 24, 30] {
            for ms in [200, 290, 300, 310, 320, 330, 340, 350, 355, 500] {
                let expected: [Command] = ms == 500 ? [.dragStart, .dragEnd] : [.click]
                var failures = 0
                for phase in 0..<100 {
                    var recognizer = GestureEngine()
                    let start = 0.25 + Double(phase) / (100 * Double(fps))
                    let end = start + Double(ms) / 1000
                    var actions = [Command]()
                    for i in 0...fps {
                        let time = Double(i) / Double(fps)
                        let hand = (start..<end).contains(time) ? closed : open
                        for action in recognizer.update(hand, at: time) {
                            if case .move = action { continue }
                            actions.append(action)
                        }
                    }
                    if actions != expected { failures += 1 }
                }
                XCTAssertEqual(failures, 0, "\(fps) fps, \(ms) ms, 100 phases")
            }
        }
    }

    func testAmbiguousReleaseAfterGapOrDisplacementCannotClick() {
        for (previous, release) in [(0.40, pose()), (0.50, pose(x: 0.04))] {
            engine = GestureEngine()
            settle(pose())
            for time in [0.17, 0.24, 0.32, previous] {
                XCTAssertEqual(engine.update(pose(gap: 0.16), at: time), [])
            }
            XCTAssertEqual(engine.update(release, at: 0.56), [])
            XCTAssertEqual(engine.gesture, .idle)
        }
        settle(pose(), at: 1)
        _ = engine.update(pose(gap: 0.16), at: 1.16)
        _ = engine.update(pose(gap: 0.16), at: 1.22)
        XCTAssertEqual(engine.update(pose(x: 0.04), at: 1.27), [])
        settle(pose(), at: 2)
        _ = engine.update(pose(gap: 0.16), at: 2.16)
        _ = engine.update(pose(gap: 0.16), at: 2.22)
        XCTAssertEqual(engine.update(pose(), at: 2.22 + 4.0 / 30), [])
    }

    func testQuickSecondPinchKeepsPointingWithoutNewDwellOrCursorJump() {
        settle(pose())
        let closed = pose(gap: 0.16)
        _ = engine.update(closed, at: 0.15)
        _ = engine.update(closed, at: 0.20)
        XCTAssertEqual(engine.update(pose(gap: 0.45), at: 0.25), [.click])
        XCTAssertEqual(engine.update(pose(gap: 0.45, x: 0.006), at: 0.30), [])
        XCTAssertEqual(engine.update(closed, at: 0.35), [])
        XCTAssertEqual(engine.update(closed, at: 0.40), [])
        XCTAssertEqual(engine.update(pose(), at: 0.45), [.click])
        // A single-frame pinch following the second release is still noise.
        XCTAssertEqual(engine.update(closed, at: 0.50), [])
        XCTAssertEqual(engine.update(pose(), at: 0.55), [])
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

extension GestureEngineTests {
    func testCalibrationRequiresSeparatedStableHoldsAndMapsBothExtremes() throws {
        let left = pose(x: -0.17, y: -0.06)
        let right = pose(x: 0.17, y: 0.24)
        var run = CalibrationRun()
        for i in 0..<10 { run.update(left, at: Double(i) / 24) }
        run.update(nil, at: 0.45)
        XCTAssertEqual(run.progress, 0)
        for i in 0...20 { run.update(left, at: 0.5 + Double(i) / 24) }
        XCTAssertEqual(run.step, .lowerRight)
        for i in 0...20 { run.update(left, at: 1.4 + Double(i) / 24) }
        XCTAssertEqual(run.step, .lowerRight)
        for i in 0...20 { run.update(right, at: 2.4 + Double(i) / 24) }
        XCTAssertEqual(run.step, .pinch)
        for i in 0...20 { run.update(pose(gap: 0.24), at: 3.4 + Double(i) / 24) }
        XCTAssertEqual(run.step, .complete)
        let calibration = try XCTUnwrap(run.result)
        XCTAssertEqual(calibration.contact, 0.325, accuracy: 0.001)
        engine = GestureEngine(options: MotionOptions(calibration: calibration))
        XCTAssertEqual(settle(left), [.move(.zero)])
        _ = engine.reset()
        XCTAssertEqual(settle(right), [.move(CGPoint(x: 1, y: 1))])
        _ = engine.update(pose(gap: 0.31), at: 0.15)
        XCTAssertEqual(engine.gesture, .pinching)
        XCTAssertNil(HandCalibration(near: .zero, far: .zero, contact: 0.24))
    }

    func testPredictionReducesLagButDoesNotJumpWhenDirectionChanges() throws {
        func path(_ predict: Bool) -> [CGFloat] {
            var e = GestureEngine(options: MotionOptions(prediction: predict))
            return [0.0, 0, 0, 0, 0.02, 0.04, 0.06, 0.02].enumerated().compactMap { i, x in
                guard case .move(let point) = e.update(pose(x: x), at: Double(i) * 0.04).first else { return nil }
                return point.x
            }
        }
        let filtered = path(false)
        let predicted = path(true)
        XCTAssertEqual(filtered.count, predicted.count)
        XCTAssertGreaterThan(predicted.count, 3)
        XCTAssertGreaterThan(predicted[2], filtered[2])
        XCTAssertLessThanOrEqual(predicted[2] - filtered[2], 0.016)
        XCTAssertLessThan(try XCTUnwrap(predicted.last), predicted[predicted.count - 2])
    }

    func testInertiaDecaysOnlyWhileMaintainingTheV() {
        engine = GestureEngine(options: MotionOptions(inertia: true))
        settle(pose(2))
        _ = engine.update(pose(2, y: -0.05), at: 0.16)
        guard case let .scroll(_, coast) = engine.update(pose(2, y: -0.05), at: 0.21).first else {
            return XCTFail("Missing momentum")
        }
        XCTAssertTrue((1...30).contains(coast))
        XCTAssertEqual(engine.update(nil, at: 0.26), [])
        XCTAssertEqual(engine.update(pose(2), at: 0.30), [])
        XCTAssertEqual(engine.update(pose(2), at: 0.44), [])
        XCTAssertEqual(engine.update(pose(2), at: 0.52), [])
    }

    func testPairRequiresTwoPinchesAndNeverEmitsPointerEvents() {
        func hands(_ span: Double) -> [HandPose] {
            [pose(gap: 0.18, x: span / -2), pose(gap: 0.18, x: span / 2)]
        }
        var pair = PairZoom()
        XCTAssertNil(PairZoom.distance([pose(), pose()]))
        XCTAssertNil(PairZoom.distance(hands(0.10)))
        for i in 0...9 { XCTAssertEqual(pair.update(hands(0.35), at: Double(i) / 24), []) }
        XCTAssertTrue(pair.active)
        XCTAssertEqual(pair.update(hands(0.45).reversed(), at: 0.42), [.zoomIn])
        XCTAssertEqual(pair.update(hands(0.35), at: 0.50), [])
        XCTAssertEqual(pair.update(hands(0.35), at: 0.61), [.zoomOut])
        XCTAssertEqual(pair.update([pose()], at: 0.67), [])
        XCTAssertFalse(pair.active)
        XCTAssertEqual(pair.update(hands(0.52), at: 0.71), [])
    }

    func testLearnedSignsUseOnlyFeaturesAndRequireAValidRelease() throws {
        var trainer = SignTraining()
        for i in 0...40 {
            trainer.update(pose(2, x: Double(i) * 0.003), at: Double(i) / 30)
        }
        let template = try XCTUnwrap(trainer.template)
        let data = try JSONEncoder().encode(template)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [Double]])
        XCTAssertEqual(object.keys.sorted(), ["means"])
        XCTAssertEqual(object["means"]?.count, 10)
        var classifier = SignRecognizer(requireNeutral: true)
        func feed(_ hand: HandPose?, from: Int) -> [Int] {
            (from..<(from + 24)).compactMap { classifier.update(hand, templates: [template], at: Double($0) / 24) }
        }
        XCTAssertEqual(feed(pose(2), from: 0), [])
        XCTAssertEqual(feed(pose(4), from: 24), [])
        XCTAssertEqual(feed(pose(2, palm: 0.12, aspect: 1.2), from: 48), [0])
        XCTAssertEqual(feed(nil, from: 72), [])
        XCTAssertEqual(feed(pose(2), from: 96), [])
        XCTAssertEqual(feed(pose(4), from: 120), [])
        XCTAssertEqual(feed(pose(2), from: 144), [0])
    }

    func testUnstableRecordingAndAmbiguousMatchesDoNotTrigger() throws {
        var trainer = SignTraining()
        for i in 0...60 { trainer.update(pose(i % 2 == 0 ? 2 : 3), at: Double(i) / 24) }
        XCTAssertNil(trainer.template)
        for i in 61...100 { trainer.update(pose(3), at: Double(i) / 24) }
        let t = try XCTUnwrap(trainer.template)
        XCTAssertTrue(t.overlaps(t))
        var classifier = SignRecognizer()
        for i in 0...50 { XCTAssertNil(classifier.update(pose(3), templates: [t, t], at: Double(i) / 24)) }
    }
}
