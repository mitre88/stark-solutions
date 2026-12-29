import AppKit
import SwiftUI
import StarkCore

struct PreferencesPanel: View {
    @ObservedObject var session: SessionController
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var screens = [DisplayChoice]()
    @State private var available = [String: String]()
    @State private var appID = ""
    @State private var appPreset = LayoutPreset.presentation

    private func setting<T>(_ path: WritableKeyPath<ControlSettings, T>) -> Binding<T> {
        Binding(get: { session.controls[keyPath: path] },
                set: { next in session.edit { $0[keyPath: path] = next } })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                switch session.page {
                case .general: general
                case .motion: motion
                case .actions: actions
                case .apps: profiles
                default: EmptyView()
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 4).padding(.bottom, 12)
        }
        .id(session.page)
        .onAppear { screens = DisplayChoice.available }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = DisplayChoice.available
        }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 25, weight: .semibold)).accessibilityAddTraits(.isHeader)
            footnote(detail)
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Color.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: session.page == .motion ? 10 : 12, content: content)
            .font(.system(size: 14, weight: .medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func row<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(name)
            Spacer(minLength: 5)
            content()
        }
    }

    private func toggle(_ title: String, _ path: WritableKeyPath<ControlSettings, Bool>) -> some View {
        row(title) { Toggle(title, isOn: setting(path)).labelsHidden().toggleStyle(.switch) }
    }

    private var general: some View {
        Group {
            heading("General", "Elige la apariencia de la ventana y la pantalla que controlará tu mano.")
            group {
                row("Apariencia") {
                    Picker("Apariencia", selection: setting(\.appearance)) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 296)
                }
                if reduceTransparency && session.controls.appearance == .glass {
                    footnote("macOS tiene activada la opción Reducir transparencia. Se usará una superficie sólida.")
                }
                Hairline()
                toggle("Indicador flotante durante el control", \.showBadge)
                footnote("Muestra el gesto y el atajo de parada encima de otras ventanas. No intercepta clics.")
            }
            group {
                row("Pantalla de destino") {
                    Picker("Pantalla de destino", selection: Binding(
                        get: { session.selectedDisplay }, set: { session.selectDisplay($0) }
                    )) {
                        Text("Principal").tag(CGDirectDisplayID?.none)
                        ForEach(screens) { screen in
                            Text(screen.name).tag(Optional(screen.id))
                        }
                    }.labelsHidden().frame(width: 232)
                }
                footnote("La selección dura esta sesión. Si cambia la conexión de las pantallas, el control se pausa.")
                Hairline()
                LaunchPreference()
            }
        }
    }

    private var motion: some View {
        Group {
            heading("Movimiento", "Prueba los ajustes en el laboratorio antes de activar el control.")
            group {
                row("Mano para el puntero") {
                    Picker("Mano", selection: setting(\.hand)) {
                        ForEach(HandSide.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 195)
                }
                HStack {
                    footnote(session.controls.calibration == nil ? "Alcance automático" : "Alcance calibrado")
                    Spacer()
                    Button("Calibrar la mano") { session.navigate(.calibration) }
                }
                Hairline()
                slider("Suavizado", \.smoothing, range: 0...1, step: 0.05)
                toggle("Anticipar movimientos suaves", \.prediction)
            }
            group {
                slider("Velocidad de desplazamiento", \.speed, range: 0.5...2, step: 0.1)
                toggle("Inercia mientras mantienes la V", \.inertia)
                Hairline()
                slider("Recorrido por paso de zoom", \.zoomStep, range: 0.15...0.38, step: 0.01, suffix: " de palma")
                toggle("Zoom con dos manos", \.pairZoom)
                footnote("Haz dos pinzas, espera y separa o acerca las manos. Al soltarlas se pausa el control.")
            }
            Button("Restablecer movimiento") {
                session.edit {
                    $0.smoothing = 0.5; $0.prediction = true; $0.inertia = true
                    $0.speed = 1; $0.zoomStep = 0.22; $0.pairZoom = false
                }
            }
        }
    }

    private func slider(_ name: String, _ path: WritableKeyPath<ControlSettings, Double>,
                        range: ClosedRange<Double>, step: Double, suffix: String = "") -> some View {
        let number = Int((session.controls[keyPath: path] * 100).rounded())
        return row(name) {
            Slider(value: setting(path), in: range, step: step) { Text(name) }
                .labelsHidden().frame(width: 160)
            Text("\(number) %\(suffix)").monospacedDigit().font(.system(size: 12))
                .frame(minWidth: 50, alignment: .trailing)
        }
    }

    private var actions: some View {
        Group {
            heading("Acciones", "Cambia lo que hace cada gesto. Los perfiles por aplicación tienen prioridad sobre estas asignaciones.")
            group {
                row("Partir de un perfil") {
                    Menu(layoutName) {
                        ForEach(LayoutPreset.allCases, id: \.self) { preset in
                            Button(preset.title) { session.edit { $0.layout = preset.layout } }
                        }
                    }.frame(width: 196)
                }
                Hairline()
                mapping("Pinza breve", \.layout.tap)
                mapping("Tres dedos a la izquierda", \.layout.left)
                mapping("Tres dedos a la derecha", \.layout.right)
                mapping("Abrir pinza de zoom", \.layout.open)
                mapping("Cerrar pinza de zoom", \.layout.close)
            }
            footnote("Con Clic puedes hacer dos pinzas rápidas o mantener una para arrastrar. Si asignas Doble clic o Clic secundario a la pinza, el arrastre se desactiva. El zoom con dos manos conserva su acción.")
            HStack {
                Button("Restablecer acciones") { session.edit { $0.layout = ActionLayout() } }
                Spacer()
                Button("Crear una señal") { session.navigate(.signs) }
            }
        }
    }

    private var layoutName: String {
        LayoutPreset.allCases.first { $0.layout == session.controls.layout }?.title ?? "Personalizado"
    }

    private func mapping(_ name: String, _ path: WritableKeyPath<ControlSettings, MappedAction>) -> some View {
        row(name) { actionPicker(name, selection: setting(path), allowDisabled: true) }
    }

    private var profiles: some View {
        Group {
            heading("Por aplicación", "Asigna un perfil a una app abierta. Al cambiar de app se suelta cualquier arrastre antes de aplicar las nuevas acciones.")
            group {
                row("Aplicación abierta") {
                    Picker("Aplicación abierta", selection: $appID) {
                        Text("Seleccionar app…").tag("")
                        ForEach(available.keys.sorted { (available[$0] ?? "") < (available[$1] ?? "") }, id: \.self) { key in
                            Text(available[key] ?? key).tag(key)
                        }
                    }.labelsHidden().frame(width: 212)
                    Button { loadApps() } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Actualizar aplicaciones")
                }
                row("Perfil") {
                    Picker("Perfil", selection: $appPreset) {
                        ForEach(LayoutPreset.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 244)
                }
                footnote(describe(appPreset.layout))
                HStack {
                    Spacer()
                    Button("Guardar perfil") {
                        guard let title = available[appID] else { return }
                        session.edit { $0.apps[appID] = AppProfile(name: title, preset: appPreset) }
                        appID = ""
                    }.disabled(available[appID] == nil)
                }
            }.onAppear { loadApps() }
            if session.controls.apps.isEmpty {
                Label("Las demás apps usan las acciones generales.", systemImage: "slider.horizontal.3")
                    .font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
            } else {
                ForEach(session.controls.apps.keys.sorted(), id: \.self) { key in
                    if let profile = session.controls.apps[key] {
                        group {
                            row(profile.name) {
                                Text(profile.preset.title).foregroundStyle(Color.strongBlue)
                                Button { session.edit { $0.apps[key] = nil } } label: { Image(systemName: "trash") }
                                    .accessibilityLabel("Eliminar perfil de \(profile.name)")
                            }
                        }
                    }
                }
            }
        }
    }

    private func describe(_ layout: ActionLayout) -> String {
        "Pinza breve · \(layout.tap.title)     ← \(layout.left.title)     → \(layout.right.title)"
    }

    private func loadApps() {
        var result = [String: String]()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                  let name = app.localizedName else { continue }
            result[id] = name
        }
        available = result
        if available[appID] == nil { appID = "" }
    }
}
