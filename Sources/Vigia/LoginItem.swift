import Foundation
import ServiceManagement

@MainActor
enum LoginItem {
    private static let registeredKey = "loginItemRegistered"

    static func enableIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: registeredKey) else { return }

        let service = SMAppService.mainApp
        guard service.status != .enabled, service.status != .requiresApproval else {
            defaults.set(true, forKey: registeredKey)
            return
        }

        do {
            try service.register()
            defaults.set(true, forKey: registeredKey)
        } catch {
            NSLog("Vigia: não consegui registrar o item de início de sessão — %@", error.localizedDescription)
        }
    }
}
