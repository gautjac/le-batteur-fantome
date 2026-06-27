import SwiftUI
import AppKit

/// An invisible AppKit view that captures the drum-pad keys (F/J/D/K) as
/// key-down events and routes them to the séance, so you can play the kit from
/// the home row while watching the grid. We use a local NSEvent monitor scoped
/// to the window's key events; SwiftUI's `.onKeyPress` is finicky for rapid
/// percussive input, so an AppKit responder is the dependable house approach.
struct KeyCatcher: NSViewRepresentable {
    let onLane: (Lane) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let v = CatcherView()
        v.onLane = onLane
        return v
    }
    func updateNSView(_ nsView: CatcherView, context: Context) {
        nsView.onLane = onLane
    }

    final class CatcherView: NSView {
        var onLane: ((Lane) -> Void)?
        private var monitor: Any?

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
            installMonitorIfNeeded()
        }

        private func installMonitorIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                // Ignore when typing into a text field.
                if let responder = self.window?.firstResponder,
                   responder is NSTextView { return event }
                guard !event.isARepeat,
                      let chars = event.charactersIgnoringModifiers?.lowercased(),
                      let ch = chars.first else { return event }
                if let lane = Lane.allCases.first(where: { $0.key == ch }) {
                    self.onLane?(lane)
                    return nil   // consume
                }
                return event
            }
        }

        deinit {
            if let m = monitor { NSEvent.removeMonitor(m) }
        }
    }
}
