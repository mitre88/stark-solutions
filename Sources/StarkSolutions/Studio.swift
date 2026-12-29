import SwiftUI

struct Studio: View {
    @ObservedObject var session: SessionController
    @State private var selected: Guide
    @State private var step: Int
    @State private var showPair = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var glass: Bool { session.controls.appearance == .glass && !reduceTransparency }
    private var performance: Bool { session.page == .performance }

    init(session: SessionController, guide: Guide = .zoom, step: Int = 0) {
        self.session = session
        _selected = State(initialValue: guide)
        _step = State(initialValue: step)
    }

    private var layout: ActionLayout {
        session.testingCamera ? ActionLayout() : (session.activeProfile?.preset.layout ?? session.controls.layout)
    }
    private var active: Guide { session.tracking == .pair ? .zoom : (Guide(session.gesture) ?? selected) }
    private var pairChoice: Bool {
        session.controls.pairZoom && !session.signMode && active == .zoom && session.mode == .off
    }
    private var pairLesson: Bool { session.tracking == .pair || (pairChoice && showPair) }
    private var status: String {
        if session.testingCamera { return "Prueba de 10 s" }
        switch session.mode {
        case .off: return "Cámara apagada"
        case .starting: return "Iniciando cámara"
        case .preview: return "Solo vista previa"
        case .controlling: return "Control activo · ⌃⌥Esc"
        }
    }

    private var reading: String {
        if session.tracking == .multiple { return "Muestra solo una mano" }
        if session.tracking == .incomplete { return "Muestra los dedos y la muñeca" }
        if let feedback = session.feedback { return feedback }
        if session.signMode { return "Mis señales · Alterna con una postura de descanso" }
        if session.tracking == .pair { return session.gesture == .zooming ? "Zoom a dos manos" : "Mantén las dos pinzas" }
        if session.lighting == .dark && session.tracking == .empty { return "Falta luz · Ilumina tu mano" }
        if let guide = Guide(session.gesture) { return guide.title(for: layout) }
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
                    switch session.page {
                    case .guide: lesson
                    case .performance: PerformancePanel(session: session)
                    case .practice, .calibration, .signs:
                        Laboratory(session: session, lab: session.lab)
                    case .general, .motion, .actions, .apps:
                        PreferencesPanel(session: session)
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
        .background {
            if glass { FrostedSurface().overlay(Color.surface.opacity(0.63)).ignoresSafeArea() }
            else { Color.surface }
        }
        .foregroundStyle(Color.ink)
        .ignoresSafeArea(.container, edges: .top)
        .tint(.accentBlue)
        .preferredColorScheme(session.controls.appearance == .dark ? .dark : .light)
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
            HStack(spacing: 3) {
                tab("Guía", "hand.point.up.left", .guide, session.page.canControl)
                tab("Laboratorio", "scope", .practice, session.page.inLab)
                tab("Ajustes", "slider.horizontal.3", .general, session.page.inSettings)
            }
            .padding(4)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
            .disabled(session.testingCamera)
            Spacer()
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

    private func tab(_ label: String, _ icon: String, _ page: Page, _ selected: Bool) -> some View {
        Button { session.navigate(page) } label: {
            Label(label, systemImage: icon)
                .font(.system(size: 13, weight: .semibold)).fixedSize()
                .foregroundStyle(selected ? Color.strongBlue : .secondaryInk)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(selected ? Color.surface : .clear, in: RoundedRectangle(cornerRadius: 9))
                .shadow(color: Color.black.opacity(selected ? 0.045 : 0), radius: 2, y: 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func sidebarLink(_ title: String, _ detail: String, _ symbol: String, _ page: Page) -> some View {
        SidebarItem(title: title, detail: detail, symbol: symbol, selected: session.page == page) {
            session.navigate(page)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.page.inLab ? "Laboratorio" : (session.page.inSettings ? "Ajustes" : "Guía de gestos"))
                .font(.system(size: 16, weight: .semibold))
                .padding(.leading, 12).padding(.top, 9).padding(.bottom, 9)
            if session.page.inLab {
                sidebarLink("Práctica", "Seis ejercicios", "scope", .practice)
                sidebarLink("Calibrar la mano", session.controls.hand.title, "hand.point.up", .calibration)
                sidebarLink("Mis señales", "\(session.controls.signs.count) de 3 guardadas", "hand.raised", .signs)
            } else if session.page.inSettings {
                sidebarLink("General", "Apariencia y pantalla", "gearshape", .general)
                sidebarLink("Movimiento", "Puntero, scroll y zoom", "cursorarrow.motionlines", .motion)
                sidebarLink("Acciones", "Atajos y gestos", "keyboard", .actions)
                sidebarLink("Por aplicación", "Perfiles automáticos", "macwindow.on.rectangle", .apps)
            } else {
                ForEach(Guide.allCases, id: \.self) { guide in
                    let isPair = pairLesson && guide == .zoom
                    SidebarItem(title: isPair ? "Zoom a dos manos" : guide.title(for: layout),
                                detail: isPair ? "Una pinza en cada mano" : guide.detail, symbol: guide.symbol,
                                selected: !performance && !session.signMode && active == guide) {
                        if session.signMode { session.useSigns(false) }
                        selected = guide
                        session.dismissNotice()
                        step = 0
                        session.navigate(.guide)
                    }
                    .disabled(session.signMode && session.controlling)
                }
            }
            Spacer(minLength: 6)
            if session.page.inLab {
                Label("En el laboratorio, los gestos solo afectan a esta ventana.", systemImage: "lock.shield")
                    .font(.system(size: 13)).lineSpacing(2).foregroundStyle(Color.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true).padding(12)
            }
            Hairline().padding(.horizontal, 10).padding(.bottom, 6)
            SidebarItem(title: "Rendimiento", detail: session.profile.name,
                        symbol: "speedometer", selected: performance) {
                session.navigate(performance ? .guide : .performance)
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        .padding(14)
        .frame(width: 274)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.panel.opacity(glass ? 0.62 : 1))
    }

    private var lesson: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Text(session.signMode ? "Mis señales" : (pairLesson ? "Zoom a dos manos" : active.title(for: layout)))
                    .font(.system(size: 25, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 5)
                if pairChoice {
                    Picker("Ilustración de zoom", selection: $showPair) {
                        Text("Una mano").tag(false)
                        Text("Dos manos").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 206)
                } else if let profile = session.activeProfile, !session.signMode, !session.testingCamera, !pairLesson {
                    Text("\(profile.name) · \(profile.preset.title)").lineLimit(1)
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.strongBlue)
                        .padding(.vertical, 5).padding(.horizontal, 10)
                        .background(Color.powder, in: Capsule())
                }
                ForEach(session.signMode || pairChoice || session.activeProfile != nil || layout != ActionLayout() ? [] : active.shortcuts, id: \.self) { combination in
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
                if session.mode == .off && session.signMode {
                    SignOverview(signs: session.controls.signs)
                } else if session.mode == .off {
                    GestureDiagram(guide: selected, step: step, paired: pairLesson)
                } else {
                    HandOverlay(viewfinder: session.viewfinder, loading: session.mode == .starting)
                    if session.running {
                        HStack(spacing: 10) {
                            Image(systemName: "viewfinder")
                            Text(reading).fontWeight(.semibold)
                            Spacer()
                            LiveReadings(store: session.readings)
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
            } else if session.signMode {
                Label("Primero muestra una postura distinta durante un instante. Mantén tu señal hasta que se reconozca. Descansa antes de repetir.", systemImage: "hand.raised")
                    .font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(minHeight: 90)
            } else {
                StepGuide(steps: pairLesson ? Guide.pairSteps : active.steps(for: layout), step: $step)
                    .padding(.top, 18)
            }
        }
        .onChange(of: active) { _, _ in step = 0 }
        .onChange(of: pairLesson) { _, _ in step = 0 }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.accentBlue)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.page.inLab ? "Práctica sin control" : (session.page.inSettings ? "Ajustes locales" : "Procesamiento local")).font(.system(size: 13, weight: .semibold))
                Text(session.page.inSettings ? "Los cambios se guardan en esta Mac." : "El video no se guarda ni se envía.")
                    .font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
            }
            Spacer()
            if session.page.inSettings {
                Button("Volver a la guía") { session.navigate(.guide) }.buttonStyle(StudioButton(primary: true))
            } else if session.page == .signs && session.mode == .off {
                Button("Volver a la guía") { session.navigate(.guide) }.buttonStyle(StudioButton())
            } else {
                if session.page.canControl && !session.controls.signs.isEmpty && !session.controlling && !session.testingCamera {
                    Picker("Modo", selection: Binding(get: { session.signMode }, set: { session.useSigns($0) })) {
                        Text("Gestos").tag(false)
                        Text("Mis señales").tag(true)
                    }.labelsHidden().frame(width: 125)
                }
                if session.mode == .off && session.page.canControl {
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
                if session.running && !session.testingCamera && session.page.canControl {
                    Button { session.toggleControl() } label: {
                        Label(session.controlling ? "Pausar control" : "Activar control",
                              systemImage: session.controlling ? "pause.fill" : "hand.raised.fill")
                    }
                    .buttonStyle(StudioButton(primary: true))
                    .disabled(session.tracking == .multiple && !session.controlling)
                    .help("El control requiere permiso de Accesibilidad.")
                }
            }
        }
        .padding(.horizontal, 26)
        .frame(height: 78)
    }
}

private struct LiveReadings: View {
    @ObservedObject var store: MetricsStore

    var body: some View {
        if let frames = store.current?.frames {
            HStack(spacing: 10) {
                Text("\(frames.framesPerSecond) fps")
                Text("·").accessibilityHidden(true)
                Text("\(frames.latencyMS) ms")
            }
        }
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
    let steps: [Guide.Step]
    @Binding var step: Int

    var body: some View {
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
