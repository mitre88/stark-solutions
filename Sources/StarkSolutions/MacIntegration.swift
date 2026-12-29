import AppKit
import ServiceManagement
import SwiftUI

struct DisplayChoice: Identifiable {
    let id: CGDirectDisplayID
    let name: String

    @MainActor static func id(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    @MainActor static var available: [Self] {
        NSScreen.screens.compactMap { screen in
            guard let id = id(of: screen) else { return nil }
            return Self(id: id, name: screen.localizedName)
        }
    }
}

/// Nonactivating, click-through and never visible while practicing or idle.
@MainActor
final class GestureBadge: ObservableObject {
    private var panel: NSPanel?
    private let label = BadgeLabel()

    func show(_ title: String?, display: CGDirectDisplayID?) {
        guard let title else {
            panel?.orderOut(nil)
            panel = nil
            label.text = ""
            return
        }
        label.text = title
        let screen = NSScreen.screens.first { DisplayChoice.id(of: $0) == (display ?? CGMainDisplayID()) }
        guard let screen else { return }
        let window = panel ?? NSPanel(contentRect: NSRect(x: 0, y: 0, width: 276, height: 60),
                                      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        if panel == nil {
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.level = .floating
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.animationBehavior = .none
            window.contentView = NSHostingView(rootView: BadgeView(label: label))
            panel = window
        }
        let frame = screen.visibleFrame
        let origin = NSPoint(x: frame.midX - 138, y: frame.minY + 24)
        if window.frame.origin != origin { window.setFrameOrigin(origin) }
        if !window.isVisible { window.orderFrontRegardless() }
    }
}

private final class BadgeLabel: ObservableObject {
    @Published var text = ""
}

private struct BadgeView: View {
    @ObservedObject var label: BadgeLabel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill").font(.system(size: 20)).foregroundStyle(Color(hex: 0x8FC5FF))
            VStack(alignment: .leading, spacing: 2) {
                Text(label.text).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text("Stark Solutions  ·  ⌃⌥Esc para detener").font(.system(size: 11)).opacity(0.82)
            }
        }.frame(width: 276, height: 60).foregroundStyle(Color.white)
            .background(Color(hex: 0x152339).opacity(0.93), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct LaunchPreference: View {
    @State private var status = SMAppService.mainApp.status
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Abrir al iniciar sesión").font(.system(size: 14, weight: .medium))
                Spacer()
                Toggle("Abrir al iniciar sesión", isOn: Binding(
                    get: { status == .enabled || status == .requiresApproval },
                    set: { enabled in
                        busy = true
                        problem = nil
                        Task { @MainActor in
                            defer { busy = false; status = SMAppService.mainApp.status }
                            do {
                                if enabled { try SMAppService.mainApp.register() }
                                else { try await SMAppService.mainApp.unregister() }
                            } catch {
                                problem = "No se pudo cambiar el inicio. Usa una copia estable en Aplicaciones y revisa Ajustes del Sistema."
                            }
                        }
                    }
                )).labelsHidden().toggleStyle(.switch).disabled(busy)
            }
            if status == .requiresApproval || problem != nil {
                if let problem { Text(problem).font(.caption).foregroundStyle(Color.alertInk) }
                Button("Revisar ítems de inicio") { SMAppService.openSystemSettingsLoginItems() }
            } else {
                Text("La app siempre abre con cámara y control apagados.")
                    .font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }
}

struct FrostedSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
