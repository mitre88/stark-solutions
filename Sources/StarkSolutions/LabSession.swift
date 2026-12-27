import Foundation
import Combine
import StarkCore

/// All enrollment state lives here, separate from saved settings. A complete
/// recording is a draft until the user explicitly accepts it.
@MainActor
final class LabSession: ObservableObject {
    enum Activity: Equatable { case idle, calibrating, learning, testing }
    @Published private(set) var activity: Activity = .idle
    @Published private(set) var progress = 0.0
    @Published private(set) var step = CalibrationRun.Step.upperLeft
    @Published private(set) var calibration: HandCalibration?
    @Published private(set) var draft: SignTemplate?
    @Published private(set) var message: String?
    @Published private(set) var match: String?

    private var run = CalibrationRun()
    private var training = SignTraining()
    private var recognizer = SignRecognizer()
    private var began: TimeInterval?

    func begin(_ activity: Activity) {
        reset()
        self.activity = activity
    }

    func reset() {
        activity = .idle
        run = CalibrationRun()
        training = SignTraining()
        recognizer = SignRecognizer()
        step = .upperLeft
        calibration = nil
        draft = nil
        progress = 0
        match = nil
        message = nil
        began = nil
    }

    func cancelRecording() {
        if activity != .idle { reset() }
    }

    func finish(_ text: String) {
        reset()
        message = text
    }

    func receive(_ pose: HandPose?, at time: TimeInterval, signs: [PersonalSign]) {
        guard activity != .idle else { return }
        if began == nil { began = time }
        guard let began, time - began < 45 else {
            finish("Prueba terminada. Puedes empezar de nuevo.")
            return
        }
        switch activity {
        case .idle: return
        case .calibrating:
            run.update(pose, at: time)
            if step != run.step { step = run.step }
            if progress != run.progress { progress = run.progress }
            if let result = run.result {
                calibration = result
                activity = .idle
            }
        case .learning:
            // Give the user time to put their hand in position after clicking.
            guard time - began > 1 else { return }
            training.update(pose, at: time)
            if progress != training.progress { progress = training.progress }
            guard let shape = training.template else { return }
            if signs.contains(where: { $0.shape.overlaps(shape) }) {
                finish("Esta señal se parece a otra guardada. Cambia la postura e inténtalo de nuevo.")
            } else {
                draft = shape
                activity = .idle
            }
        case .testing:
            if let index = recognizer.update(pose, templates: signs.map(\.shape), at: time) {
                match = "\(signs[index].name) · \(signs[index].action.title)"
            }
            if !recognizer.latched, match != nil { match = nil }
            if progress != recognizer.progress { progress = recognizer.progress }
        }
    }
}
