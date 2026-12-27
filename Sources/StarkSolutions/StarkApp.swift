import SwiftUI

@main
struct StarkApp: App {
    @StateObject private var session = SessionController(driver: MacEventDriver(), shortcut: EmergencyStop())

    @State private var requestedCheck = CommandLine.arguments.contains("--camera-check")

    var body: some Scene {
        Window("Stark Solutions", id: "studio") {
            Studio(session: session)
                .onAppear {
                    if requestedCheck {
                        requestedCheck = false
                        session.runCameraCheck()
                    }
                }
                .onDisappear { session.stop() }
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
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .commands { CommandGroup(replacing: .newItem) {} }

        MenuBarExtra("Stark Solutions", systemImage: session.controlling ? "hand.raised.fill" : "hand.raised") {
            StatusMenu(session: session)
        }
    }
}

private struct StatusMenu: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var session: SessionController

    var body: some View {
        Button("Mostrar Stark Solutions") {
            openWindow(id: "studio")
            NSApp.activate(ignoringOtherApps: true)
        }
        if session.controlling {
            Button("Pausar control") { session.pause() }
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
