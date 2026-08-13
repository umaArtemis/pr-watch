import AppKit
import Combine
import SwiftUI

final class MenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

@MainActor
final class StatusItemController: NSObject, NSWindowDelegate {
    private let store: PullRequestStore
    private let statusItem: NSStatusItem
    private let panel: MenuPanel
    private var cancellable: AnyCancellable?
    private var closedAt: Date?

    init(store: PullRequestStore) {
        self.store = store
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let hosting = NSHostingView(rootView: MenuView().environmentObject(store))
        hosting.frame = NSRect(x: 0, y: 0, width: 440, height: 200)

        let container = NSVisualEffectView(frame: hosting.frame)
        container.material = .popover
        container.state = .active
        container.blendingMode = .behindWindow
        container.wantsLayer = true
        container.layer?.cornerRadius = 11
        container.layer?.masksToBounds = true
        container.autoresizingMask = [.width, .height]
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        panel = MenuPanel(
            contentRect: hosting.frame,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.contentView = container
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        super.init()

        panel.delegate = self

        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggle)
        statusItem.button?.imagePosition = .imageLeading
        updateButton()

        cancellable = store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateButton() }

        GlobalHotKey.optionP.register { [weak self] in self?.toggle() }
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        button.image = menuBarIcon(symbol: store.menuBarSymbol, color: store.menuBarColor)
        button.title = store.menuBarBadge.map { " \($0)" } ?? ""
        button.font = .menuBarFont(ofSize: 0)
    }

    @objc func toggle() {
        if panel.isVisible {
            close()
        } else {
            guard Date().timeIntervalSince(closedAt ?? .distantPast) > 0.2 else { return }
            show()
        }
    }

    private func close() {
        closedAt = Date()
        panel.orderOut(nil)
    }

    private func show() {
        positionPanel()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        store.setPanelOpen(true)
        Task { await store.refresh() }
    }

    private func hide() {
        panel.orderOut(nil)
        store.setPanelOpen(false)
    }

    private func positionPanel() {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }

        let buttonInScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main
        let size = panel.frame.size

        var origin = NSPoint(
            x: buttonInScreen.midX - size.width / 2,
            y: buttonInScreen.minY - size.height - 6
        )

        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            origin.y = max(origin.y, visible.minY + 8)
        }

        panel.setFrameOrigin(origin)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

func menuBarIcon(symbol: String, color: NSColor) -> NSImage {
    let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
    let fallback = NSImage(systemSymbolName: "circle", accessibilityDescription: "PR Watch")!

    guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: "PR Watch"),
          let glyph = base.withSymbolConfiguration(configuration) else {
        return fallback
    }

    let tinted = NSImage(size: glyph.size, flipped: false) { rect in
        glyph.draw(in: rect)
        color.set()
        rect.fill(using: .sourceAtop)
        return true
    }
    tinted.isTemplate = false
    return tinted
}
