import Foundation
import StarkCore

enum Page: Equatable {
    case guide, performance, practice, calibration, signs, general, motion, actions, apps
    var inLab: Bool { self == .practice || self == .calibration || self == .signs }
    var canControl: Bool { self == .guide || self == .performance }
    var inSettings: Bool { !canControl && !inLab }
}

enum Appearance: String, Codable, CaseIterable {
    case light, dark, glass
    var title: String {
        switch self {
        case .light: return "Claro"
        case .dark: return "Oscuro"
        case .glass: return "Translúcido"
        }
    }
}

enum HandSide: String, CaseIterable, Codable {
    case left, right
    var title: String { self == .left ? "Izquierda" : "Derecha" }
}

extension SystemAction {
    var title: String {
        switch self {
        case .missionControl: return "Mission Control"
        case .previousSpace: return "Escritorio anterior"
        case .nextSpace: return "Escritorio siguiente"
        case .previousApp: return "App anterior"
        case .nextApp: return "Cambiar de app"
        case .previousSlide: return "Diapositiva anterior"
        case .nextSlide: return "Diapositiva siguiente"
        case .previousTrack: return "Pista anterior"
        case .nextTrack: return "Pista siguiente"
        case .playPause: return "Reproducir o pausar"
        case .volumeUp: return "Subir volumen"
        case .volumeDown: return "Bajar volumen"
        case .mute: return "Silenciar o activar sonido"
        case .brightnessUp: return "Subir brillo"
        case .brightnessDown: return "Bajar brillo"
        }
    }
}

enum MappedAction: Codable, Hashable {
    case disabled, click, doubleClick, rightClick, back, forward, zoomIn, zoomOut
    case system(SystemAction)

    static let choices: [Self] = [.disabled, .click, .doubleClick, .rightClick, .back, .forward, .zoomIn, .zoomOut]
        + SystemAction.allCases.map(Self.system)

    var title: String {
        switch self {
        case .disabled: return "Sin acción"
        case .click: return "Clic"
        case .doubleClick: return "Doble clic"
        case .rightClick: return "Clic secundario"
        case .back: return "Atrás"
        case .forward: return "Adelante"
        case .zoomIn: return "Ampliar"
        case .zoomOut: return "Reducir"
        case .system(let key): return key.title
        }
    }

    var command: Command? {
        switch self {
        case .disabled: return nil
        case .click: return .click
        case .doubleClick: return .doubleClick
        case .rightClick: return .rightClick
        case .back: return .back
        case .forward: return .forward
        case .zoomIn: return .zoomIn
        case .zoomOut: return .zoomOut
        case .system(let key): return .system(key)
        }
    }
}

enum LayoutPreset: String, CaseIterable, Codable {
    case standard, presentation, media, spaces
    var title: String {
        switch self {
        case .standard: return "Navegación"
        case .presentation: return "Presentaciones"
        case .media: return "Multimedia"
        case .spaces: return "Escritorios"
        }
    }
    var layout: ActionLayout {
        switch self {
        case .standard: return ActionLayout()
        case .presentation:
            return ActionLayout(tap: .system(.nextSlide), left: .system(.nextSlide), right: .system(.previousSlide))
        case .media:
            return ActionLayout(tap: .system(.playPause), left: .system(.nextTrack), right: .system(.previousTrack),
                                open: .system(.volumeUp), close: .system(.volumeDown))
        case .spaces:
            return ActionLayout(tap: .system(.missionControl), left: .system(.nextSpace), right: .system(.previousSpace))
        }
    }
}

struct ActionLayout: Codable, Equatable {
    var tap: MappedAction = .click
    var left: MappedAction = .forward
    var right: MappedAction = .back
    var open: MappedAction = .zoomIn
    var close: MappedAction = .zoomOut

    func translate(_ command: Command) -> Command? {
        switch command {
        case .click: return tap.command
        case .back: return right.command
        case .forward: return left.command
        case .zoomIn: return open.command
        case .zoomOut: return close.command
        default: return command
        }
    }
}

struct AppProfile: Equatable, Codable {
    var name: String
    var preset: LayoutPreset
}

struct PersonalSign: Equatable, Codable, Identifiable {
    var id = UUID()
    var name: String
    var shape: SignTemplate
    var action: MappedAction
}

/// Deliberately excludes live state, display identifiers, authorization and
/// the list of running applications. Sign-only mode is armed per session.
struct ControlSettings: Equatable, Codable {
    var appearance = Appearance.light
    var hand = HandSide.right
    var left: HandCalibration?
    var right: HandCalibration?
    var smoothing = 0.5
    var prediction = true
    var inertia = true
    var speed = 1.0
    var zoomStep = 0.22
    var pairZoom = false
    var showBadge = false
    var layout = ActionLayout()
    var apps = [String: AppProfile]()
    var signs = [PersonalSign]()

    var calibration: HandCalibration? {
        get { hand == .right ? right : left }
        set { if hand == .right { right = newValue } else { left = newValue } }
    }

    var motion: MotionOptions {
        MotionOptions(calibration: calibration, smoothing: smoothing, prediction: prediction,
                      inertia: inertia, zoomStep: zoomStep, scrollSpeed: speed)
    }

    func actions(for bundle: String?) -> ActionLayout {
        guard let bundle, let profile = apps[bundle] else { return layout }
        return profile.preset.layout
    }

    static func load(_ preferences: UserDefaults?) -> Self {
        guard let data = preferences?.data(forKey: "controls.v3"), data.count <= 128_000,
              var decoded = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        if decoded.left?.isValid != true { decoded.left = nil }
        if decoded.right?.isValid != true { decoded.right = nil }
        decoded.signs = Array(decoded.signs.filter { $0.shape.isValid }.prefix(3))
        decoded.speed = decoded.motion.scrollSpeed
        decoded.smoothing = decoded.motion.smoothing
        decoded.zoomStep = decoded.motion.zoomStep
        return decoded
    }

    func save(_ preferences: UserDefaults?) {
        guard let preferences, let data = try? JSONEncoder().encode(self) else { return }
        preferences.set(data, forKey: "controls.v3")
    }
}
