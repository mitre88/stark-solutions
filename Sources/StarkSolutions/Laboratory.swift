import SwiftUI
import StarkCore

struct Laboratory: View {
    @ObservedObject var session: SessionController
    @ObservedObject var lab: LabSession
    @State private var signTitle = ""
    @State private var signAction = MappedAction.system(.playPause)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if session.notice != nil { Notice(session: session) }
            switch session.page {
            case .practice: PracticeBoard(practice: session.practice, session: session)
            case .calibration: calibration
            case .signs: signs
            default: EmptyView()
            }
        }
    }

    private var calibration: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Calibrar la mano").font(.system(size: 25, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("Mano", selection: Binding(get: { session.controls.hand },
                                                 set: { side in session.edit { $0.hand = side } })) {
                    ForEach(HandSide.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 192)
                .disabled(lab.activity != .idle || lab.calibration != nil)
            }
            HStack(spacing: 12) {
                numberedStep(0, "Arriba a la izquierda")
                Hairline()
                numberedStep(1, "Abajo a la derecha")
                Hairline()
                numberedStep(2, "Pinza")
            }
            ZStack {
                if session.mode == .off {
                    TrainingField()
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 0))
                        path.addLine(to: CGPoint(x: 220, y: 120))
                    }.stroke(Color.strongBlue.opacity(0.50), style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                        .frame(width: 220, height: 120)
                    marker(1).offset(x: -110, y: -60)
                    marker(2).offset(x: 110, y: 60)
                    Image(systemName: "hand.point.up.left.fill").font(.system(size: 42))
                        .padding(12).background(Color.surface, in: Circle()).foregroundStyle(Color.strongBlue)
                } else {
                    HandOverlay(viewfinder: session.viewfinder, loading: session.mode == .starting)
                    if lab.activity == .calibrating {
                        GeometryReader { geometry in
                            let w = min(geometry.size.width, geometry.size.height * 16 / 9)
                            let h = min(geometry.size.height, geometry.size.width * 9 / 16)
                            let first = lab.step == .upperLeft
                            let pinch = lab.step == .pinch
                            marker(currentStep + 1)
                                .position(x: geometry.size.width / 2 + (pinch ? 0 : w * (first ? -0.28 : 0.28)),
                                          y: geometry.size.height / 2 + (pinch ? 0 : h * (first ? -0.25 : 0.16)))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.dividerLine))
            .layoutPriority(-1)
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(calibrationTitle).font(.system(size: 15, weight: .semibold))
                    Text(calibrationHint).font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if lab.calibration != nil {
                    Button("Descartar") { lab.reset() }.buttonStyle(.plain)
                    Button("Guardar") { session.saveCalibration() }.buttonStyle(StudioButton(primary: true))
                } else if lab.activity == .calibrating {
                    Button("Cancelar") { session.stop() }.buttonStyle(StudioButton())
                } else {
                    if session.controls.calibration != nil {
                        Button("Restablecer") { session.edit { $0.calibration = nil }; lab.reset() }
                            .buttonStyle(.plain).foregroundStyle(Color.strongBlue)
                    }
                    Button("Calibrar") { session.beginLab(.calibrating) }.buttonStyle(StudioButton(primary: true))
                }
            }.frame(minHeight: 66)
        }
    }

    private func marker(_ n: Int) -> some View {
        ZStack {
            Circle().fill(Color.accentBlue)
            Circle().stroke(.white, lineWidth: 2)
            Circle().trim(from: 0, to: lab.progress).stroke(Color(hex: 0x68DBFF),
                style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(n)").foregroundStyle(.white).font(.system(size: 20, weight: .bold))
        }.frame(width: 50, height: 50).shadow(color: Color.accentBlue.opacity(0.28), radius: 9)
    }

    private var currentStep: Int {
        switch lab.step {
        case .upperLeft: return 0
        case .lowerRight: return 1
        case .pinch: return 2
        case .complete: return 3
        }
    }

    private func numberedStep(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 6) {
            Text("\(number + 1)").font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24).foregroundStyle(currentStep == number ? Color.white : .strongBlue)
                .background(currentStep == number ? Color.accentBlue : .powder, in: Circle())
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
        }.fixedSize()
    }

    private var calibrationTitle: String {
        if lab.calibration != nil { return "Tu alcance está listo" }
        if lab.activity == .calibrating {
            switch lab.step {
            case .upperLeft: return "Apunta arriba a la izquierda"
            case .lowerRight: return "Apunta abajo a la derecha"
            default: return "Junta el índice y el pulgar"
            }
        }
        return session.controls.calibration == nil ? "Encuentra tu alcance cómodo" : "Calibración guardada en esta Mac"
    }

    private var calibrationHint: String {
        if let message = lab.message { return message }
        if lab.calibration != nil { return "Guarda el ajuste o repite los tres pasos." }
        if lab.activity == .calibrating {
            if session.tracking == .multiple || session.tracking == .pair { return "Muestra una sola mano." }
            if session.tracking != .single { return "Mantén la muñeca y los cinco dedos en el encuadre." }
            if lab.step == .pinch { return "Mantén la pinza hasta que se cierre el anillo." }
            return "Extiende solo el índice. No necesitas tocar el número. Mantén la posición 0,6 s."
        }
        return "Selecciona tu mano. Al calibrar, la cámara medirá dos posiciones y una pinza."
    }

    private var signs: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mis señales").font(.system(size: 25, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text("Aprende una postura con la cámara. Sus proporciones, nombre y acción se guardan en esta Mac.")
                .font(.system(size: 13)).foregroundStyle(Color.secondaryInk).fixedSize(horizontal: false, vertical: true)
            if lab.activity != .idle || lab.draft != nil {
                if lab.draft != nil {
                    ZStack {
                        TrainingField()
                        VStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 46)).foregroundStyle(Color.strongBlue)
                            Text("Postura capturada").font(.system(size: 19, weight: .semibold))
                            Text("Elige un nombre y una acción para guardarla.").foregroundStyle(Color.secondaryInk)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 14)).layoutPriority(-1)
                    HStack {
                        TextField("Nombre de la señal", text: $signTitle).textFieldStyle(.roundedBorder)
                        actionPicker("Acción", selection: $signAction)
                        Button("Descartar") { signTitle = ""; lab.reset() }
                        Button("Guardar") {
                            session.saveSign(signTitle, action: signAction)
                            signTitle = ""
                        }.disabled(signTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } else {
                    HandOverlay(viewfinder: session.viewfinder, loading: session.mode == .starting)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 14)).layoutPriority(-1)
                    ProgressView(value: lab.progress, total: 1).accessibilityLabel("Estabilidad de la señal")
                    HStack {
                        Text(signHint).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Terminar") { session.stop() }.buttonStyle(StudioButton())
                    }
                }
            } else {
                SignOverview(signs: session.controls.signs, change: { id, action in
                    session.edit { settings in
                        if let index = settings.signs.firstIndex(where: { $0.id == id }) {
                            settings.signs[index].action = action
                        }
                    }
                }, delete: { id in
                    session.edit { $0.signs.removeAll { $0.id == id } }
                    lab.reset()
                }).layoutPriority(-1)
                Text(lab.message ?? "Después de guardar, selecciona Mis señales en la guía. Elige una postura distinta de tu mano en reposo.")
                    .font(.system(size: 13)).foregroundStyle(Color.secondaryInk).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if !session.controls.signs.isEmpty {
                        Button("Probar señales") { session.beginLab(.testing) }.buttonStyle(StudioButton())
                    }
                    Spacer()
                    Button { session.beginLab(.learning) } label: {
                        Label("Aprender señal", systemImage: "plus")
                    }.buttonStyle(StudioButton(primary: true)).disabled(session.controls.signs.count >= 3)
                }
            }
        }
    }

    private var signHint: String {
        if lab.activity == .testing {
            return lab.match ?? "Muestra una de tus señales. Aquí solo verás el nombre de la acción."
        }
        if session.tracking != .single { return "Deja una mano completa en el encuadre." }
        return "Mantén tu postura unos 1,2 segundos sin mover los dedos."
    }
}

struct SignOverview: View {
    let signs: [PersonalSign]
    var change: ((UUID, MappedAction) -> Void)?
    var delete: ((UUID) -> Void)?

    var body: some View {
        ZStack {
            TrainingField()
            if signs.isEmpty {
                VStack(spacing: 13) {
                    Image(systemName: "hand.raised.fingers.spread")
                        .font(.system(size: 52, weight: .medium)).foregroundStyle(Color.strongBlue)
                    Text("Enseña tu primera señal").font(.system(size: 19, weight: .semibold))
                    Text("Mantén una postura y asígnale una acción.").foregroundStyle(Color.secondaryInk)
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(signs.enumerated()), id: \.element.id) { index, sign in
                        HStack(spacing: 12) {
                            Text("\(index + 1)").frame(width: 28, height: 28).foregroundStyle(Color.white)
                                .background(Color.accentBlue, in: Circle())
                            Text(sign.name).fontWeight(.semibold).lineLimit(1)
                            Spacer()
                            if let change, let delete {
                                actionPicker("Acción de \(sign.name)", selection: Binding(
                                    get: { sign.action }, set: { change(sign.id, $0) }))
                                Button { delete(sign.id) } label: { Image(systemName: "trash") }
                                    .buttonStyle(.plain).foregroundStyle(Color.secondaryInk)
                                    .accessibilityLabel("Eliminar \(sign.name)")
                            } else { Text(sign.action.title).foregroundStyle(Color.strongBlue) }
                        }.padding(11).background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                }.padding(20)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.dividerLine))
    }
}

@MainActor
func actionPicker(_ label: String, selection: Binding<MappedAction>, allowDisabled: Bool = false) -> some View {
    Picker(label, selection: selection) {
        ForEach(MappedAction.choices.filter { allowDisabled || $0 != .disabled }, id: \.self) { item in
            Text(item.title).tag(item)
        }
    }.labelsHidden().frame(width: 196)
}
