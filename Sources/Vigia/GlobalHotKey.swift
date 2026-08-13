import AppKit
import Carbon.HIToolbox

@MainActor
final class GlobalHotKey {
    static let optionP = GlobalHotKey(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(optionKey))

    private static var actions: [UInt32: () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var eventHandler: EventHandlerRef?

    private let keyCode: UInt32
    private let modifiers: UInt32
    private var reference: EventHotKeyRef?
    private var identifier: UInt32?

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    var isRegistered: Bool { reference != nil }

    @discardableResult
    func register(action: @escaping () -> Void) -> Bool {
        guard reference == nil else { return true }

        Self.installHandlerIfNeeded()

        let id = Self.nextID
        Self.nextID += 1

        var hotKeyID = EventHotKeyID(signature: OSType(0x56_47_49_41), id: id)
        var created: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &created
        )

        guard status == noErr, let created else { return false }

        reference = created
        identifier = hotKeyID.id
        Self.actions[hotKeyID.id] = action
        return true
    }

    func unregister() {
        if let reference {
            UnregisterEventHotKey(reference)
        }
        if let identifier {
            Self.actions[identifier] = nil
        }
        reference = nil
        identifier = nil
    }

    private static func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let identifier = hotKeyID.id
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { GlobalHotKey.actions[identifier]?() }
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &eventHandler
        )
    }
}
