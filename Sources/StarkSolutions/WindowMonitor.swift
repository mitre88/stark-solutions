import AppKit
import SwiftUI

/// Track this window only. Switching to another app is the normal use case
/// for control and is not the same as covering the preview or closing it.
struct WindowMonitor: NSViewRepresentable {
    let session: SessionController

    func makeNSView(context: Context) -> Observer {
        let view = Observer()
        view.session = session
        return view
    }

    func updateNSView(_ nsView: Observer, context: Context) {}

    final class Observer: NSView {
        weak var session: SessionController?
        private var appeared = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let window else { return }
            appeared = false
            session?.readVisibility = { [weak self] in self?.visibility(duringStartup: false) }
            for name in [NSWindow.didChangeOcclusionStateNotification,
                         NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
                center.addObserver(self, selector: #selector(refresh), name: name, object: window)
            }
            for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                         NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
                center.addObserver(self, selector: #selector(refresh), name: name, object: NSApp)
            }
            center.addObserver(self, selector: #selector(closeSession),
                               name: NSWindow.willCloseNotification, object: window)
            DispatchQueue.main.async { [weak self] in self?.refresh() }
        }

        @objc private func refresh() {
            if let current = visibility(duringStartup: !appeared) { session?.setVisibility(current) }
        }

        private func visibility(duringStartup: Bool) -> WindowVisibility? {
            guard let window else { return nil }
            if NSApp.isHidden || window.isMiniaturized { return .hidden }
            // Early notifications may predate the first display. The existing
            // camera watchdog also samples the window after startup, including
            // when ordering out an already occluded window emits no notice.
            guard window.isVisible, window.occlusionState.contains(.visible) else {
                return duringStartup ? nil : .hidden
            }
            appeared = true
            return NSApp.isActive ? .front : .behind
        }

        @objc private func closeSession() {
            appeared = false
            session?.stop()
        }
    }
}
