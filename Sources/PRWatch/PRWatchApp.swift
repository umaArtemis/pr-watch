import AppKit
import SwiftUI

@main
enum PRWatch {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            LoginItem.enableIfNeeded()
            controller = StatusItemController(store: PullRequestStore())
        }
    }
}
