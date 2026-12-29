import StarkCore

enum Guide: String, CaseIterable {
    case pointer = "Mover el puntero"
    case click = "Hacer clic"
    case drag = "Arrastrar"
    case scroll = "Desplazar"
    case zoom = "Acercar y alejar"
    case swipe = "Atrás y adelante"

    var symbol: String {
        switch self {
        case .pointer: return "cursorarrow"
        case .click: return "cursorarrow.click"
        case .drag: return "hand.draw"
        case .scroll: return "arrow.up.and.down.and.arrow.left.and.right"
        case .zoom: return "plus.magnifyingglass"
        case .swipe: return "arrow.left.and.right"
        }
    }

    var detail: String {
        switch self {
        case .pointer: return "Un dedo"
        case .click: return "Pinza breve"
        case .drag: return "Pinza sostenida"
        case .scroll: return "Dos dedos en V"
        case .zoom: return "Pinza con la mano abierta"
        case .swipe: return "Tres dedos"
        }
    }

    var shortcuts: [String] {
        switch self {
        case .zoom: return ["⌘ +", "⌘ −"]
        case .swipe: return ["Atrás", "Adelante"]
        default: return []
        }
    }

    struct Step {
        let title: String
        let text: String

        init(_ title: String, _ text: String) {
            self.title = title
            self.text = text
        }
    }

    static let pairSteps = [
        Step("Dos pinzas", "Junta índice y pulgar en cada mano. Separa las manos a la misma altura y mantenlas quietas un instante."),
        Step("Separa", "Mantén las pinzas cerradas y aleja las manos entre sí para ampliar. El puntero se queda quieto."),
        Step("Acerca", "Acerca las manos para reducir. Si abres una pinza o retiras una mano, el control se pausa.")
    ]

    func title(for layout: ActionLayout) -> String {
        switch self {
        case .click where layout.tap != .click: return layout.tap.title
        case .drag where layout.tap != .click: return "Arrastre desactivado"
        case .swipe where layout.left != .forward || layout.right != .back: return "Deslizar tres dedos"
        case .zoom where layout.open != .zoomIn || layout.close != .zoomOut: return "Abrir y cerrar la pinza"
        default: return rawValue
        }
    }

    func steps(for layout: ActionLayout) -> [Step] {
        switch self {
        case .click where layout.tap != .click:
            return [Step("Apunta", "Extiende el índice y dobla los otros tres dedos. Acción asignada · \(layout.tap.title)."),
                    Step("Junta", "Junta un instante el pulgar y la punta del índice sin mover la palma."),
                    Step("Suelta", "Separa los dedos antes de 0,36 segundos. La pinza sostenida no inicia un arrastre.")]
        case .drag where layout.tap != .click:
            return [Step("Revisa", "La pinza breve tiene asignada otra acción. Para arrastrar, asígnale Clic en Ajustes → Acciones."),
                    Step("Comprueba", "Si la app activa tiene un perfil propio, elige Navegación en Ajustes → Por aplicación."),
                    Step("Practica", "Puedes practicar el arrastre en el Laboratorio con cualquier perfil.")]
        case .swipe where layout.left != .forward || layout.right != .back:
            return [steps[0], Step("Desliza", "Izquierda · \(layout.left.title). Derecha · \(layout.right.title)."),
                    Step("Repite", "Descansa la mano y vuelve a levantar tres dedos para repetir la acción.")]
        case .zoom where layout.open != .zoomIn || layout.close != .zoomOut:
            return [Step("Forma una O", "Junta el índice y el pulgar. Mantén extendidos los otros tres dedos."),
                    Step("Abre", "Separa el índice y el pulgar poco a poco. Acción al abrir · \(layout.open.title)."),
                    Step("Cierra", "Acerca el índice y el pulgar. Acción al cerrar · \(layout.close.title).")]
        case .zoom where layout.tap != .click:
            return [Step("Forma una O", "Junta el índice y el pulgar y extiende los otros tres dedos para hacer zoom."),
                    steps[1], steps[2]]
        default: return steps
        }
    }

    var steps: [Step] {
        switch self {
        case .pointer:
            return [
                Step("Apunta", "Extiende el índice, separa el pulgar y dobla los otros tres dedos. Mantén la muñeca a la vista."),
                Step("Mueve", "Desplaza la mano en cualquier dirección. La punta del índice guía el puntero por la pantalla elegida."),
                Step("Descansa", "Abre la mano para dejar el puntero donde está. Vuelve a apuntar cuando quieras moverlo.")
            ]
        case .click:
            return [
                Step("Apunta", "Extiende solo el índice y apunta al objeto que quieres seleccionar. Mantén la palma quieta."),
                Step("Junta", "Toca la punta del índice con el pulgar sin extender los otros tres dedos."),
                Step("Suelta", "Separa los dedos antes de 0,36 s. Para el doble clic, repite rápido en el mismo punto. Mantén la pinza para arrastrar.")
            ]
        case .drag:
            return [
                Step("Apunta", "Apunta al objeto con el índice, separa el pulgar y dobla los otros dedos."),
                Step("Sostén", "Junta el pulgar y el índice durante medio segundo. Mueve la mano sin abrir la pinza."),
                Step("Suelta", "Abre la pinza para soltar el objeto en el lugar elegido.")
            ]
        case .scroll:
            return [
                Step("Forma una V", "Extiende el índice y el medio y dobla los demás dedos. Mantén la V un instante."),
                Step("Desplaza", "Mueve la palma arriba, abajo o a los lados para recorrer el contenido."),
                Step("Descansa", "Abre la mano para detener el desplazamiento. Vuelve al centro antes de formar otra V.")
            ]
        case .zoom:
            return [
                Step("Forma una O", "Junta el índice y el pulgar. Para hacer zoom, extiende los otros tres dedos. Para hacer clic, dóblalos."),
                Step("Amplía", "Separa el índice y el pulgar poco a poco. Cada tramo de apertura amplía un paso en la app activa."),
                Step("Reduce", "Vuelve a cerrar la pinza para alejar. Para conservar el zoom actual, baja la mano sin cerrar la pinza.")
            ]
        case .swipe:
            return [
                Step("Prepara", "Extiende el índice, el medio y el anular. Dobla el meñique y espera un instante."),
                Step("Desliza", "Mueve la mano a la derecha para volver o a la izquierda para avanzar en el historial."),
                Step("Repite", "Cambia de postura y levanta tres dedos antes de repetir. Así evitas saltar varias páginas.")
            ]
        }
    }

    init?(_ gesture: StarkCore.Gesture) {
        switch gesture {
        case .idle: return nil
        case .pointing: self = .pointer
        case .pinching: self = .click
        case .dragging: self = .drag
        case .scrolling: self = .scroll
        case .zooming: self = .zoom
        case .swiping: self = .swipe
        }
    }
}
