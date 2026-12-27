import SwiftUI
import StarkCore

enum Guide: String, CaseIterable {
    case pointer = "Mover puntero"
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
        case .pointer: return "Extiende solo el índice"
        case .click: return "Pinza breve al apuntar"
        case .drag: return "Mantén la pinza y mueve"
        case .scroll: return "Mueve dos dedos en V"
        case .zoom: return "Forma una O y abre o cierra"
        case .swipe: return "Desliza tres dedos"
        }
    }

    var instruction: String {
        switch self {
        case .pointer: return "Apunta con el índice, dobla los otros dedos y separa el pulgar. Mueve la mano sin sacar la muñeca del encuadre."
        case .click: return "Primero apunta al objetivo. Junta el índice y el pulgar un instante y sepáralos sin mover la palma."
        case .drag: return "Apunta, junta el pulgar y el índice y espera medio segundo. Mueve la mano y abre la pinza para soltar."
        case .scroll: return "Extiende el índice y el medio en V. Mueve la mano hacia arriba, abajo o a los lados para desplazar el contenido."
        case .zoom: return "Junta el índice y el pulgar con los otros tres dedos extendidos. Abre la pinza para ampliar y ciérrala para reducir."
        case .swipe: return "Extiende índice, medio y anular. Espera un instante y desliza a la derecha para volver o a la izquierda para avanzar."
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

struct Studio: View {
    @ObservedObject var session: SessionController
    @State private var selected = Guide.zoom

    private var active: Guide { Guide(session.gesture) ?? selected }
    private var status: String {
        if session.testingCamera { return "Prueba de cámara · 10 s" }
        switch session.mode {
        case .off: return "Cámara apagada"
        case .starting: return "Iniciando cámara"
        case .preview: return "Solo vista previa"
        case .controlling: return "Control activo"
        }
    }

    private var reading: String {
        if session.tracking == .multiple { return "Muestra solo una mano" }
        if let feedback = session.feedback { return feedback }
        if let guide = Guide(session.gesture) { return guide.rawValue }
        return session.tracking == .empty ? "Muestra una mano" : "Mano en reposo"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    ZStack(alignment: .bottomLeading) {
                        HandOverlay(viewfinder: session.viewfinder, loading: session.mode == .starting, guide: active)
                        if session.running {
                            HStack {
                                Text(reading).fontWeight(.semibold)
                                Spacer()
                                if session.fps > 0 {
                                    Text("\(session.fps) fps").monospacedDigit()
                                }
                            }
                            .padding(12)
                            .background(.black.opacity(0.70), in: RoundedRectangle(cornerRadius: 10))
                            .padding(10)
                        }
                    }
                    .frame(width: 592, height: 333)
                    help
                }
                .frame(width: 592)
                gestures
            }
            .padding(24)
            Divider()
            footer
        }
        .frame(width: 950)
        .background(Color.ink)
        .foregroundStyle(.white)
        .tint(.signal)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.pinch.fill")
                .font(.system(size: 24))
                .foregroundStyle(Color.signal)
            Text("Stark Solutions").font(.system(size: 21, weight: .semibold))
            Spacer()
            Circle().fill(session.controlling ? Color.orange : (session.running ? .signal : .quiet))
                .frame(width: 8, height: 8)
            Text(status).fontWeight(.medium)
        }
        .padding(.leading, 90)
        .padding(.trailing, 26)
        .frame(height: 70)
    }

    private var gestures: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Guía de gestos").font(.title2.weight(.semibold))
                Spacer()
                if !session.running {
                    Text("Elige uno").font(.callout).foregroundStyle(Color.quiet)
                }
            }
            .padding(.bottom, 6)
            ForEach(Guide.allCases, id: \.self) { guide in
                Button {
                    selected = guide
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: guide.symbol)
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 28)
                            .foregroundStyle(active == guide ? Color.signal : .quiet)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(guide.rawValue).font(.system(size: 14, weight: .semibold))
                            Text(guide.detail).font(.system(size: 12)).foregroundStyle(Color.quiet)
                        }
                        Spacer(minLength: 0)
                        if active == guide {
                            Circle().fill(Color.signal).frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 62)
                    .background(active == guide ? Color.signal.opacity(0.10) : .clear,
                                in: RoundedRectangle(cornerRadius: 11))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active == guide ? .isSelected : [])
                .help(guide.instruction)
            }
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let notice = session.notice {
                Text(notice).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                if session.settings != nil {
                    Button("Abrir Ajustes del Sistema") { session.showSettings() }
                        .buttonStyle(.link)
                }
            } else {
                Text(active.rawValue).font(.system(size: 16, weight: .semibold))
                Text(active.instruction)
                    .foregroundStyle(Color.quiet)
                    .font(.system(size: 14)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if session.controlling {
                Label("Detener todo con ⌃⌥Esc", systemImage: "stop.circle")
                    .foregroundStyle(.orange)
                    .help("Control + Opción + Escape")
            } else {
                Label("Procesamiento local · Sin grabación", systemImage: "lock")
                    .foregroundStyle(Color.quiet)
            }
            Spacer()
            Button { session.mode == .off ? session.start() : session.stop() } label: {
                Label(session.mode == .off ? "Iniciar cámara" : "Apagar cámara",
                      systemImage: session.mode == .off ? "video" : "video.slash")
            }
            .buttonStyle(ActionStyle(prominent: session.mode == .off))
            Button { session.toggleControl() } label: {
                Label(session.controlling ? "Pausar control" : "Activar control",
                      systemImage: session.controlling ? "pause.fill" : "hand.raised")
            }
            .buttonStyle(ActionStyle(prominent: session.running))
            .disabled(session.testingCamera || !session.running || session.tracking == .multiple)
        }
        .padding(.horizontal, 24)
        .frame(height: 84)
    }
}

private struct ActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var prominent: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(prominent ? Color.ink : .white)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background(prominent ? Color.signal : Color.white.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 11))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.44)
    }
}
