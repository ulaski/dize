import AppKit
import Carbon

/// Sistem genelinde kısayol. Carbon'u kullanıyoruz çünkü tuşun bırakıldığını da bildiriyor
/// ve Erişilebilirlik izni istemiyor.
final class HotKey {
    enum Phase { case pressed, released }

    static let controlOption = UInt32(controlKey | optionKey)

    private static var handlers: [UInt32: (Phase) -> Void] = [:]
    private(set) static var nextID: UInt32 = 1
    private static var isInstalled = false

    private let id: UInt32
    private var reference: EventHotKeyRef?

    /// Kısayol başka bir uygulama tarafından tutuluyorsa `nil` döner.
    init?(keyCode: Int, modifiers: UInt32 = HotKey.controlOption, handler: @escaping (Phase) -> Void) {
        Self.installIfNeeded()
        id = Self.nextID
        Self.nextID += 1
        let hotKeyID = EventHotKeyID(signature: SpotifyPlayer.code("Dize"), id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), modifiers, hotKeyID, GetEventDispatcherTarget(), 0, &reference)
        guard status == noErr else { return nil }
        Self.handlers[id] = handler
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        Self.handlers[id] = nil
    }

    private static func installIfNeeded() {
        guard !isInstalled else { return }
        isInstalled = true
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let phase: Phase = GetEventKind(event) == UInt32(kEventHotKeyPressed) ? .pressed : .released
            let id = hotKeyID.id
            MainActor.assumeIsolated { HotKey.handlers[id]?(phase) }
            return noErr
        }, events.count, events, nil, nil)
    }
}
