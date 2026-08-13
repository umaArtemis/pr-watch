import AppKit
import SwiftUI

@main
struct VigiaApp: App {
    @StateObject private var store = PullRequestStore()

    var body: some Scene {
        MenuBarExtra {
            MenuView().environmentObject(store)
        } label: {
            HStack(spacing: 3) {
                Image(nsImage: menuBarIcon(symbol: store.menuBarSymbol, color: store.menuBarColor))
                if let badge = store.menuBarBadge {
                    Text(badge)
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

func menuBarIcon(symbol: String, color: NSColor) -> NSImage {
    let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
    let fallback = NSImage(systemSymbolName: "circle", accessibilityDescription: "Vigia")!

    guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: "Vigia"),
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
