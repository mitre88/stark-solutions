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
            guard let window else { return }
            let hidden = NSApp.isHidden || window.isMiniaturized
            let occluded = !window.occlusionState.contains(.visible)
            // A newly attached view can briefly report zero visible pixels.
            if !appeared && occluded && !hidden { return }
            appeared = true
            session?.setVisibility(hidden || occluded ? .hidden : (NSApp.isActive ? .front : .behind))
        }

        @objc private func closeSession() {
            appeared = false
            session?.stop()
        }
    }
}
