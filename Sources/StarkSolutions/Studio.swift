import SwiftUI

struct Studio: View {
    @ObservedObject var session: SessionController
    @State private var selected: Guide
    @State private var step: Int
    @State private var performance: Bool

    init(session: SessionController, guide: Guide = .zoom, step: Int = 0, performance: Bool = false) {
        self.session = session
        _selected = State(initialValue: guide)
        _step = State(initialValue: step)
        _performance = State(initialValue: performance)
    }

    private var active: Guide { Guide(session.gesture) ?? selected }
    private var status: String {
        if session.testingCamera { return "Prueba de 10 s" }
        switch session.mode {
        case .off: return "Cámara apagada"
        case .starting: return "Iniciando cámara"
        case .preview: return "Solo vista previa"
        case .controlling: return "Control activo"
        }
    }

    private var reading: String {
        if session.tracking == .multiple { return "Muestra solo una mano" }
        if session.tracking == .incomplete { return "Muestra los dedos y la muñeca" }
        if let feedback = session.feedback { return feedback }
        if let guide = Guide(session.gesture) { return guide.rawValue }
        return session.tracking == .empty ? "Muestra una mano" : "Mano en reposo"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            HStack(spacing: 0) {
                sidebar
                Rectangle().fill(Color.dividerLine).frame(width: 1)
                Group {
                    if performance {
                        PerformancePanel(session: session)
                    } else {
                        lesson
                    }
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            Hairline()
            footer
        }
        .frame(minWidth: 930, idealWidth: 1056, maxWidth: 1300,
               minHeight: 632, idealHeight: 704, maxHeight: 870)
        .background(.white)
        .foregroundStyle(Color.ink)
        .tint(.accentBlue)
        .preferredColorScheme(.light)
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: "hand.pinch.fill")
                .font(.system(size: 18, weight: .medium))
                .frame(width: 32, height: 32)
                .foregroundStyle(.white)
                .background(Color.accentBlue.gradient, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            Text("Stark Solutions").font(.system(size: 19, weight: .semibold))
            Spacer()
            if session.controlling {
                Label("Detener con ⌃⌥Esc", systemImage: "stop.circle")
                    .foregroundStyle(Color.alertInk)
                    .help("Control + Opción + Escape detiene el control y apaga la cámara.")
            }
            Label(status, systemImage: session.controlling ? "hand.raised.fill" :
                  (session.mode == .off ? "video.slash" : "video.fill"))
                .font(.system(size: 13, weight: .medium))
                .padding(.vertical, 7).padding(.horizontal, 12)
                .foregroundStyle(session.running ? Color.strongBlue : .secondaryInk)
                .background(session.running ? Color.powder : .panel, in: Capsule())
        }
        .padding(.leading, 88)
        .padding(.trailing, 25)
        .frame(height: 64)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Guía de gestos")
                .font(.system(size: 16, weight: .semibold))
                .padding(.leading, 12).padding(.top, 9).padding(.bottom, 9)
            ForEach(Guide.allCases, id: \.self) { guide in
                SidebarItem(title: guide.rawValue, detail: guide.detail, symbol: guide.symbol,
                            selected: !performance && active == guide) {
                    selected = guide
                    session.dismissNotice()
                    step = 0
                    performance = false
                }
            }
            Spacer(minLength: 6)
            Hairline().padding(.horizontal, 10).padding(.bottom, 6)
            SidebarItem(title: "Rendimiento", detail: session.profile.name,
                        symbol: "speedometer", selected: performance) {
                performance.toggle()
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        .padding(14)
        .frame(width: 274)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.panel)
    }

    private var lesson: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Text(active.rawValue)
                    .font(.system(size: 25, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 5)
                ForEach(active.shortcuts, id: \.self) { combination in
                    Text(combination)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .padding(.vertical, 4).padding(.horizontal, 8)
                        .foregroundStyle(Color.secondaryInk)
                        .background(Color.panel, in: RoundedRectangle(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).stroke(Color.dividerLine) }
                        .help("Atajos de la app activa. La compatibilidad depende de la distribución del teclado.")
                }
            }
            .padding(.bottom, 17)

            ZStack(alignment: .bottomLeading) {
                if session.mode == .off {
                    GestureDiagram(guide: selected, step: step)
                } else {
                    HandOverlay(viewfinder: session.viewfinder, loading: session.mode == .starting)
                    if session.running {
                        HStack(spacing: 10) {
                            Image(systemName: "viewfinder")
                            Text(reading).fontWeight(.semibold)
                            Spacer()
                            if let metrics = session.metrics {
                                Text("\(metrics.frames.framesPerSecond) fps")
                                Text("·").accessibilityHidden(true)
                                Text("\(metrics.frames.latencyMS) ms")
                            }
                        }
                        .font(.system(size: 13)).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(12)
                        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
                        .padding(12)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(Color.accentBlue.opacity(0.12)) }
            .layoutPriority(-1)

            if session.notice != nil {
                Notice(session: session)
                    .frame(maxWidth: .infinity, minHeight: 106, alignment: .leading)
            } else {
                StepGuide(guide: active, step: $step)
                    .padding(.top, 18)
            }
        }
        .onChange(of: active) { _, _ in step = 0 }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.accentBlue)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Procesamiento local").font(.system(size: 13, weight: .semibold))
                Text("El video no se guarda ni se envía.")
                    .font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
            }
            Spacer()
            if session.mode == .off {
                Button {
                    session.runCameraCheck()
                } label: {
                    Label("Probar 10 s", systemImage: "timer")
                }
                .buttonStyle(StudioButton())
                .help("Prueba de cámara con apagado automático y sin control del sistema.")
            }
            Button {
                if session.mode == .off { session.start() } else { session.stop() }
            } label: {
                Label(session.mode == .off ? "Iniciar cámara" : "Apagar cámara",
                      systemImage: session.mode == .off ? "video.fill" : "video.slash")
            }
            .buttonStyle(StudioButton(primary: session.mode == .off))
            if session.running && !session.testingCamera {
                Button { session.toggleControl() } label: {
                    Label(session.controlling ? "Pausar control" : "Activar control",
                          systemImage: session.controlling ? "pause.fill" : "hand.raised.fill")
                }
                .buttonStyle(StudioButton(primary: true))
                .disabled(session.tracking == .multiple && !session.controlling)
                .help("El control requiere permiso de Accesibilidad.")
            }
        }
        .padding(.horizontal, 26)
        .frame(height: 78)
    }
}

private struct SidebarItem: View {
    let title: String
    let detail: String
    let symbol: String
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(selected ? Color.white : .secondaryInk)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(selected ? Color.white : .secondaryInk)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 52, idealHeight: 62, maxHeight: 67)
            .foregroundStyle(selected ? Color.white : .ink)
            .background(selected ? Color.accentBlue : (hovered ? Color.dividerLine : Color.clear),
                        in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct StepGuide: View {
    let guide: Guide
    @Binding var step: Int

    var body: some View {
        let steps = guide.steps
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ForEach(steps.indices, id: \.self) { index in
                    if index > 0 { Hairline().frame(maxWidth: 88) }
                    Button { step = index } label: {
                        HStack(spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .frame(width: 26, height: 26)
                                .foregroundStyle(index == step ? Color.white : .secondaryInk)
                                .background(index == step ? Color.accentBlue : .panel, in: Circle())
                            Text(steps[index].title).font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(index == step ? Color.strongBlue : .secondaryInk)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .fixedSize()
                    .buttonStyle(.plain)
                    .accessibilityLabel("Paso \(index + 1) de 3. \(steps[index].title)")
                    .accessibilityAddTraits(index == step ? .isSelected : [])
                }
                Spacer(minLength: 0)
                Button { step = (step + 1) % steps.count } label: {
                    Image(systemName: step == 2 ? "arrow.counterclockwise" : "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.strongBlue)
                        .frame(width: 32, height: 32)
                        .background(Color.powder, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(step == 2 ? "Volver al primer paso" : "Paso siguiente")
                .help(step == 2 ? "Volver al primer paso" : "Paso siguiente")
            }
            Text(steps[step].text)
                .font(.system(size: 15)).lineSpacing(3)
                .foregroundStyle(Color.secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct Notice: View {
    @ObservedObject var session: SessionController

    var body: some View {
        if let text = session.notice {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Label(text, systemImage: session.settings == nil ? "info.circle" : "lock.circle")
                        .foregroundStyle(session.settings == nil ? Color.ink : .alertInk)
                        .font(.system(size: 14, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { session.dismissNotice() } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secondaryInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cerrar aviso")
                }
                if session.settings != nil {
                    Button("Abrir Ajustes del Sistema") { session.showSettings() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.strongBlue).fontWeight(.semibold)
                }
            }
        }
    }
}
