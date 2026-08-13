import AppKit
import SwiftUI

struct WindowSizeSync: NSViewRepresentable {
    let desiredHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let target = desiredHeight
        DispatchQueue.main.async {
            guard target > 0, let window = nsView.window else { return }
            guard abs(window.frame.height - target) > 0.5 else { return }

            var frame = window.frame
            frame.origin.y += frame.height - target
            frame.size.height = target
            window.setFrame(frame, display: true)
        }
    }
}
