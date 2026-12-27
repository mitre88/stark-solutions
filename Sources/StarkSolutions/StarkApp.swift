import SwiftUI

@main
struct StarkApp: App {
    @StateObject private var session = SessionController(
        driver: MacEventDriver(), shortcut: EmergencyStop(), preferences: .standard, limit: .current
    )

    @State private var requestedCheck = CommandLine.arguments.contains("--camera-check")
    @StateObject private var badge = GestureBadge()

    var body: some Scene {
        Window("Stark Solutions", id: "studio") {
            Studio(session: session)
                .background { WindowMonitor(session: session).frame(width: 0, height: 0) }
                .onAppear {
                    session.badge = { [badge] title, display in badge.show(title, display: display) }
                    session.changeTarget(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
                    session.updateEnergy(.current)
                    if requestedCheck {
                        requestedCheck = false
                        session.runCameraCheck()
                    }
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
                    session.changeTarget(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
                    session.screensChanged(DisplayChoice.available.map(\.id))
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
                    .receive(on: RunLoop.main)) { _ in session.updateEnergy(.current) }
                .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
                    .receive(on: RunLoop.main)) { _ in session.updateEnergy(.current) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    session.stop()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
                    session.stop()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
                    session.stop()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
                    session.stop()
                }
                .onExitCommand { session.stop() }
        }
        .defaultSize(width: 1056, height: 704)
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .commands { CommandGroup(replacing: .newItem) {} }

        MenuBarExtra("Stark Solutions", systemImage: session.controlling ? "hand.raised.fill" : (session.running ? "video" : "hand.raised")) {
            StatusMenu(session: session)
        }
    }
}

private struct StatusMenu: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var session: SessionController

    var body: some View {
        Text(session.controlling ? "Control activo" : (session.running ? "Vista previa" : "Cámara apagada"))
        if session.running {
            Text("\(session.profile.name) · hasta \(session.plan.analysisFPS) fps")
        }
        Divider()
        Button("Mostrar Stark Solutions") {
            openWindow(id: "studio")
            NSApp.activate()
        }
        if session.controlling {
            if session.visibility != .hidden {
                Button("Pausar control") { session.pause() }
            }
        }
        if session.mode != .off {
            Button("Apagar cámara y control") { session.stop() }
        }
        Divider()
        Button("Salir de Stark Solutions") {
            session.stop()
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
