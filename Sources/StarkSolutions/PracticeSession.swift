import Foundation
import Combine
import StarkCore

/// A closed, local command target. It cannot access the event driver.
@MainActor
final class PracticeSession: ObservableObject {
    enum Stage: Int, CaseIterable {
        case aim, click, drag, scroll, zoom, swipe, complete

        var title: String {
            switch self {
            case .aim: return "Apunta al círculo"
            case .click: return "Haz clic en el círculo"
            case .drag: return "Lleva la ficha a la meta"
            case .scroll: return "Desplaza la escala"
            case .zoom: return "Amplía el círculo"
            case .swipe: return "Cambia de página"
            case .complete: return "Completaste los seis gestos"
            }
        }

        var hint: String {
            switch self {
            case .aim: return "Extiende solo el índice y mueve el puntero hasta el centro azul."
            case .click: return "Apunta al círculo. Junta el índice y el pulgar un instante y suelta."
            case .drag: return "Sobre la ficha, mantén la pinza medio segundo. Deslízala a la derecha y suelta."
            case .scroll: return "Forma una V con el índice y el medio. Mueve la mano hacia arriba o abajo."
            case .zoom: return "Forma una O con el pulgar y el índice. Extiende los otros dedos y abre la pinza."
            case .swipe: return "Extiende índice, medio y anular. Mantén la postura y desliza hacia un lado."
            case .complete: return "Ya puedes repetir los ejercicios o ir a la guía para probar el control de la Mac."
            }
        }
    }

    @Published private(set) var stage = Stage.aim
    @Published private(set) var cursor = CGPoint(x: 0.18, y: 0.72)
    @Published private(set) var holding = false
    @Published private(set) var distance = 0
    @Published private(set) var zoom = 0
    @Published private(set) var missed = false
    static let target = CGPoint(x: 0.32, y: 0.50)
    static let goal = CGPoint(x: 0.76, y: 0.50)

    func reset() {
        stage = .aim
        cursor = CGPoint(x: 0.18, y: 0.72)
        distance = 0
        zoom = 0
        missed = false
        cancelDrag()
    }

    func cancelDrag() {
        if holding { holding = false }
    }

    private func inside(_ point: CGPoint) -> Bool {
        hypot((cursor.x - point.x) / 0.085, (cursor.y - point.y) / 0.17) <= 1
    }

    func accept(_ command: Command) {
        switch command {
        case .move(let point), .drag(let point):
            guard point.x.isFinite, point.y.isFinite else { return }
            cursor = CGPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
            if stage == .aim && inside(Self.target) { stage = .click }
            if missed && inside(Self.target) { missed = false }
        case .click where stage == .click:
            if inside(Self.target) { missed = false; stage = .drag } else { missed = true }
        case .dragStart where stage == .drag:
            holding = inside(Self.target)
            missed = !holding
        case .dragEnd where holding:
            holding = false
            if inside(Self.goal) { stage = .scroll } else { missed = true }
        case .scroll(_, let dy) where stage == .scroll:
            distance = min(180, max(-180, distance + min(110, max(-110, dy))))
            if abs(distance) >= 180 { stage = .zoom }
        case .zoomIn where stage == .zoom:
            zoom += 1
            if zoom >= 2 { stage = .swipe }
        case .zoomOut where stage == .zoom:
            zoom = max(0, zoom - 1)
        case .back, .forward:
            if stage == .swipe { stage = .complete }
        default: break
        }
    }
}
