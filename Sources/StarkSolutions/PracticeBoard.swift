import SwiftUI
import StarkCore

struct PracticeBoard: View {
    @ObservedObject var practice: PracticeSession
    @ObservedObject var session: SessionController
    @State private var dragOrigin: PracticeSession.Stage?
    @State private var lastY: CGFloat?
    private let symbols = ["cursorarrow", "cursorarrow.click", "hand.draw",
                           "arrow.up.and.down", "plus.magnifyingglass", "arrow.left.and.right"]

    private let names = ["Puntero", "Clic", "Arrastre", "Desplazar", "Zoom", "Página"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(practice.stage.title).font(.system(size: 25, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(practice.stage.hint)
                        .font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if session.mode != .off {
                    HandOverlay(viewfinder: session.viewfinder, loading: session.mode == .starting)
                        .frame(width: 136, height: 77)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }.frame(minHeight: 74, alignment: .leading)
            GeometryReader { geometry in
                ZStack {
                    TrainingField()
                    content(in: geometry.size)
                    if practice.stage.rawValue < 3 {
                        Image(systemName: "cursorarrow")
                            .font(.system(size: 23, weight: .medium))
                            .foregroundStyle(Color.ink)
                            .shadow(color: .surface, radius: 2)
                            .position(x: geometry.size.width * practice.cursor.x + 6,
                                      y: geometry.size.height * practice.cursor.y + 9)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard session.mode == .off, dragOrigin == nil else { return }
                    if case .active(let location) = phase {
                        practice.accept(.move(normalize(location, in: geometry.size)))
                    }
                }
                .gesture(pointerPractice(in: geometry.size))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.dividerLine))
            }
            .frame(minHeight: 140).layoutPriority(-1)
            HStack(alignment: .top, spacing: 6) {
                ForEach(symbols.indices, id: \.self) { index in
                    let done = practice.stage.rawValue > index
                    let active = practice.stage.rawValue == index
                    if index > 0 {
                        Rectangle().fill(done || active ? Color.accentBlue : .dividerLine)
                            .frame(height: 2).padding(.top, 15).accessibilityHidden(true)
                    }
                    VStack(spacing: 4) {
                        Image(systemName: done ? "checkmark" : symbols[index])
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 32, height: 32)
                            .foregroundStyle(active ? Color.white : (done ? .strongBlue : .secondaryInk))
                            .background(active ? Color.accentBlue : (done ? .powder : .panel), in: Circle())
                        Text(names[index])
                            .font(.system(size: 12, weight: active ? .bold : .medium))
                            .foregroundStyle(active || done ? Color.strongBlue : .secondaryInk)
                    }
                    .frame(width: 64)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Ejercicio \(index + 1), \(names[index])")
                    .accessibilityValue(done ? "Completado" : (active ? "Actual" : "Pendiente"))
                }
                Text("\(min(6, practice.stage.rawValue + 1)) / 6")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit().fixedSize()
                    .padding(.leading, 8).padding(.top, 8).foregroundStyle(Color.secondaryInk)
            }
            HStack {
                Label(practice.missed ? "Vuelve a apuntar al centro de la ficha." : statusHint,
                      systemImage: practice.missed ? "scope" : (session.running ? "hand.raised" : "computermouse"))
                    .font(.system(size: 13))
                    .foregroundStyle(practice.missed ? Color.alertInk : .secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { practice.reset() } label: {
                    Label("Reiniciar", systemImage: "arrow.counterclockwise")
                }.buttonStyle(.plain).foregroundStyle(Color.strongBlue).fixedSize()
            }.frame(minHeight: 32)
        }
    }

    private var statusHint: String {
        if session.mode == .starting { return "Preparando la cámara integrada…" }
        if session.running {
            switch session.tracking {
            case .empty: return "Muestra una mano a la cámara."
            case .incomplete: return "Incluye los dedos y la muñeca."
            case .multiple: return "Deja una sola mano a la vista."
            case .pair: return "Zoom a dos manos"
            case .single: return Guide(session.gesture)?.rawValue ?? "Mano detectada"
            }
        }
        switch practice.stage {
        case .aim: return "Usa el trackpad o inicia la cámara para practicar con la mano."
        case .click: return "Haz clic con el trackpad o inicia la cámara para hacer la pinza."
        case .drag: return "Arrastra la ficha con el trackpad o inicia la cámara para usar la mano."
        case .scroll: return "Con el trackpad, arrastra la escala hacia arriba o abajo."
        case .zoom: return practice.zoom == 0 ? "Con el trackpad, haz dos clics en la lupa." : "Haz un clic más en la lupa."
        case .swipe: return "Con el trackpad, arrastra la página hacia un lado."
        case .complete: return "Tus resultados solo se conservan durante esta sesión."
        }
    }

    @ViewBuilder private func content(in size: CGSize) -> some View {
        let diameter = min(112, min(size.width * 0.16, size.height * 0.35))
        switch practice.stage {
        case .aim, .click, .drag:
            let dragging = practice.stage == .drag
            let target = practice.holding ? practice.cursor : PracticeSession.target
            if dragging {
                Path { p in
                    p.move(to: CGPoint(x: size.width * 0.32, y: size.height / 2))
                    p.addLine(to: CGPoint(x: size.width * 0.76, y: size.height / 2))
                }
                .stroke(Color.strongBlue.opacity(0.42), style: StrokeStyle(lineWidth: 2, dash: [5, 6]))
                Circle().fill(Color.surface).overlay(Circle().strokeBorder(
                    Color.strongBlue, style: StrokeStyle(lineWidth: 2.5, dash: [5, 5])))
                    .overlay { Image(systemName: "flag.fill").foregroundStyle(Color.strongBlue) }
                    .frame(width: diameter, height: diameter).position(x: size.width * 0.76, y: size.height / 2)
            }
            ZStack {
                ForEach(1..<4) { index in
                    Circle().stroke(Color.accentBlue.opacity(0.20 / Double(index)), lineWidth: 1.5)
                        .frame(width: diameter + CGFloat(index) * 26)
                }
                Circle().fill(Color.accentBlue.opacity(0.11)).frame(width: diameter + 14)
                Circle().fill(Color.accentBlue.gradient)
                    .overlay {
                        Image(systemName: dragging ? "hand.draw.fill" : "scope")
                            .font(.system(size: diameter * 0.41, weight: .medium)).foregroundStyle(.white)
                    }
                    .frame(width: diameter)
                    .shadow(color: Color.accentBlue.opacity(0.25), radius: 14, y: 7)
            }.position(x: size.width * target.x, y: size.height * target.y)
            if !dragging {
                VStack(alignment: .leading, spacing: 7) {
                    Text(practice.stage == .aim ? "01   /   Puntero" : "02   /   Clic")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.strongBlue)
                    Text(practice.stage == .aim ? "Llega al centro" : "Junta y suelta")
                        .font(.system(size: 21, weight: .semibold))
                }.position(x: size.width * 0.70, y: size.height / 2)
            }
        case .scroll:
            VStack(spacing: 8) {
                ForEach(-7...7, id: \.self) { n in
                    Capsule().fill(n == 0 ? Color.accentBlue : .mutedInk.opacity(0.5))
                        .frame(width: n == 0 ? 140 : (n.isMultiple(of: 3) ? 98 : 58), height: n == 0 ? 5 : 2)
                }
            }.offset(y: CGFloat(practice.distance) / 180 * size.height * 0.35)
            Text("\(abs(practice.distance) * 100 / 180) %").font(.title2.monospacedDigit())
                .position(x: size.width * 0.72, y: size.height * 0.5)
        case .zoom:
            let d = diameter * (practice.zoom == 0 ? 1 : 1.4)
            Circle().fill(Color.accentBlue.opacity(0.2)).frame(width: d, height: d)
                .overlay(Circle().stroke(Color.accentBlue, lineWidth: 2))
            Image(systemName: "plus.magnifyingglass").font(.largeTitle).foregroundStyle(Color.strongBlue)
        case .swipe:
            HStack(spacing: 34) {
                Image(systemName: "arrow.left")
                Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                    .font(.system(size: 72, weight: .regular))
                Image(systemName: "arrow.right")
            }.font(.title).foregroundStyle(Color.strongBlue)
        case .complete:
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 56))
                Text("6 de 6").font(.title.bold())
            }.foregroundStyle(Color.strongBlue)
        }
    }

    private func normalize(_ position: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: position.x / max(1, size.width), y: position.y / max(1, size.height))
    }

    private func pointerPractice(in size: CGSize) -> some SwiftUI.Gesture {
        DragGesture(minimumDistance: 0).onChanged { value in
            guard session.mode == .off else { return }
            if dragOrigin == nil {
                dragOrigin = practice.stage
                practice.accept(.move(normalize(value.startLocation, in: size)))
                if dragOrigin == .drag { practice.accept(.dragStart) }
            }
            if dragOrigin == .scroll {
                let dy = Int((value.location.y - (lastY ?? value.startLocation.y)) * 2.5)
                practice.accept(.scroll(dx: 0, dy: dy))
                lastY = value.location.y
            } else {
                practice.accept(.drag(normalize(value.location, in: size)))
            }
        }.onEnded { value in
            defer { dragOrigin = nil; lastY = nil }
            guard session.mode == .off else { return }
            switch dragOrigin {
            case .click: practice.accept(.click)
            case .drag: practice.accept(.dragEnd)
            case .zoom where hypot(value.location.x - size.width / 2, value.location.y - size.height / 2) < 70:
                practice.accept(.zoomIn)
            case .swipe where abs(value.translation.width) > 65:
                practice.accept(value.translation.width > 0 ? .back : .forward)
            default: break
            }
        }
    }
}

struct TrainingField: View {
    var body: some View {
        Canvas { context, size in
            var points = Path()
            for x in stride(from: CGFloat(12), to: size.width, by: 20) {
                for y in stride(from: CGFloat(12), to: size.height, by: 20) {
                    points.addEllipse(in: CGRect(x: x, y: y, width: 1.4, height: 1.4))
                }
            }
            context.fill(points, with: .color(.strongBlue.opacity(0.14)))
        }.background(LinearGradient(colors: [.powder, .panel], startPoint: .topLeading, endPoint: .bottomTrailing))
        .accessibilityHidden(true)
    }
}
