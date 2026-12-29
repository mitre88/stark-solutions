import SwiftUI

struct PerformancePanel: View {
    @ObservedObject var session: SessionController

    private var info: String {
        switch session.limit {
        case .critical: return "Temperatura crítica. La cámara permanecerá apagada hasta que la Mac se enfríe."
        case .hot: return "Temperatura alta. Se limita el seguimiento a 12 fps."
        case .lowPower: return "Ahorrar batería está activo en macOS. El seguimiento se limita a 15 fps."
        case .normal:
            if session.waitingForHand { return "Esperando una mano. El análisis baja a \(session.plan.analysisFPS) fps." }
            if session.running {
                return "Límite actual de \(session.plan.analysisFPS) fps. El análisis se ajusta a la batería y la temperatura."
            }
            if session.lastCheck != nil {
                return "Resultados de la última prueba de 10 segundos. La cámara está apagada."
            }
            return "Inicia la cámara para medir el consumo de la app en esta Mac."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 15) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Rendimiento")
                        .font(.system(size: 25, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(info).foregroundStyle(Color.secondaryInk)
                        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if session.mode != .off {
                    HandOverlay(viewfinder: session.viewfinder, loading: false)
                        .frame(width: 112, height: 63)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .frame(height: 66, alignment: .leading)

            PerformanceReadings(store: session.readings, report: session.lastCheck?.metrics)
                .padding(.top, 15)
            Spacer(minLength: 16)

            Text("Perfil de seguimiento").font(.system(size: 16, weight: .semibold))
            HStack(spacing: 10) {
                ForEach(PerformanceProfile.allCases, id: \.self) { option in
                    profileButton(option)
                }
            }
            .padding(.top, 11)
            Spacer(minLength: 16)

            Hairline()
            HStack(spacing: 16) {
                Text("Mantener el control al ocultar la ventana")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Toggle("Mantener el control al ocultar la ventana", isOn: Binding(
                    get: { session.allowHiddenControl },
                    set: { session.setHiddenControl($0) }
                ))
                .labelsHidden().toggleStyle(.switch)
            }
            .padding(.top, 12)
            Text(session.allowHiddenControl
                 ? "Con el control activo se siguen los gestos sin dibujar video. Si solo estás practicando, la cámara se apaga al ocultar la ventana."
                 : "La cámara y el control se apagan al minimizar o cubrir por completo la ventana. Volver a abrirla no reinicia la cámara.")
                .font(.system(size: 13)).lineSpacing(2)
                .foregroundStyle(Color.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Spacer(minLength: 12)
            if session.notice != nil {
                Notice(session: session)
            } else if let report = session.lastCheck {
                Label(report.summary, systemImage: "checkmark.circle")
                    .font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Sin una mano, el control se pausa a los 5 s y la vista previa se apaga al minuto.",
                      systemImage: "timer")
                    .font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PerformanceReadings: View {
    @ObservedObject var store: MetricsStore
    let report: RuntimeMetrics?

    var body: some View {
        let metrics = store.current ?? report
        HStack(spacing: 0) {
            metric("Seguimiento", metrics?.frames.framesPerSecond, "fps",
                   "Fotogramas analizados por segundo.")
            split
            metric("Latencia", metrics?.frames.latencyMS, "ms",
                   "Mediana desde la captura hasta la app. Percentil 95 \(metrics.map { "\($0.frames.p95MS) ms" } ?? "pendiente").")
            split
            metric("CPU de la app", metrics?.cpuPercent, "%",
                   "100 % equivale a un núcleo. No incluye el trabajo de la GPU.")
            split
            metric("Potencia", metrics?.powerMW, "mW",
                   "Potencia media del proceso según macOS. La raya indica que el contador aún no está disponible.")
            split
            metric("Pico de RAM", metrics?.peakMiB, "MiB",
                   "Máximo de memoria residente de la app desde el inicio del proceso.")
        }
        .padding(.vertical, 14)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 13))
    }

    private var split: some View {
        Rectangle().fill(Color.dividerLine).frame(width: 1, height: 38)
    }

    private func metric(_ title: String, _ value: Int?, _ unit: String, _ description: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.map { String($0) } ?? "—")
                    .font(.system(size: 22, weight: .semibold)).monospacedDigit()
                Text(unit).font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .accessibilityElement(children: .combine)
        .accessibilityHint(description)
        .help(description)
    }
}

private extension PerformancePanel {
    func profileButton(_ option: PerformanceProfile) -> some View {
        let chosen = session.profile == option
        let icon = option == .saver ? "leaf" : (option == .balanced ? "gauge.with.dots.needle.50percent" : "bolt")
        return Button { session.selectProfile(option) } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Image(systemName: icon).font(.system(size: 16, weight: .medium))
                    Spacer()
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(chosen ? Color.accentBlue : Color.mutedInk)
                }
                Text(option.name).font(.system(size: 15, weight: .semibold))
                Text("Hasta \(option.activeFPS) fps").font(.system(size: 12))
                    .foregroundStyle(Color.secondaryInk)
            }
            .padding(13)
            .foregroundStyle(chosen ? Color.strongBlue : .ink)
            .background(chosen ? Color.powder : .surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(chosen ? Color.accentBlue : .dividerLine, lineWidth: chosen ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
