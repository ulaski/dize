// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon
import SwiftUI

/// The key that shows the lyrics, together with the modifiers J and K share with it.
struct Shortcut: Equatable {
    enum Problem { case needsModifiers, reserved }

    var keyCode: Int
    var modifiers: NSEvent.ModifierFlags

    static let standard = Shortcut(keyCode: kVK_ANSI_L, modifiers: [.control, .option])
    static let previousLine = kVK_ANSI_J, underline = kVK_ANSI_K

    private static let symbols: [(flag: NSEvent.ModifierFlags, carbon: Int, symbol: String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]

    /// Two modifiers keep it from swallowing ordinary shortcuts such as ⌘C in every other app.
    var problem: Problem? {
        if [Self.previousLine, Self.underline].contains(keyCode) { return .reserved }
        return Self.symbols(for: modifiers).count < 2 ? .needsModifiers : nil
    }

    var carbonModifiers: UInt32 {
        Self.symbols.reduce(0) { modifiers.contains($1.flag) ? $0 | UInt32($1.carbon) : $0 }
    }

    var caps: [String] { Self.symbols(for: modifiers) + [Self.name(of: keyCode)] }
    var label: String { caps.joined() }

    static func symbols(for modifiers: NSEvent.ModifierFlags) -> [String] {
        symbols.filter { modifiers.contains($0.flag) }.map(\.symbol)
    }

    /// What is printed on the key in the current keyboard layout.
    static func name(of keyCode: Int) -> String {
        if let special = specialNames[keyCode] { return special }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "#\(keyCode)" }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0, length = 0, characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters)
        }
        let name = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return status == noErr && !name.isEmpty ? name.uppercased() : "#\(keyCode)"
    }

    private static let specialNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
}

extension Shortcut {
    private static let key = "shortcut"

    init?(in defaults: UserDefaults) {
        guard let saved = defaults.array(forKey: Self.key) as? [Int], saved.count == 2 else { return nil }
        self.init(keyCode: saved[0], modifiers: NSEvent.ModifierFlags(rawValue: UInt(saved[1])))
        if problem != nil { return nil }
    }

    func save(in defaults: UserDefaults) {
        defaults.set([keyCode, Int(modifiers.rawValue)], forKey: Self.key)
    }
}

/// Listens for a new shortcut and tries it out right away.
@Observable
final class ShortcutRecorder {
    private(set) var held: NSEvent.ModifierFlags = []
    private(set) var message: String?
    private(set) var succeeded = false
    @ObservationIgnored private let apply: (Shortcut) -> Bool

    /// `apply` returns `false` if another app already has the shortcut.
    init(apply: @escaping (Shortcut) -> Bool) { self.apply = apply }

    func hold(_ modifiers: NSEvent.ModifierFlags) { held = modifiers.intersection([.control, .option, .shift, .command]) }

    func press(_ keyCode: Int) {
        let shortcut = Shortcut(keyCode: keyCode, modifiers: held)
        succeeded = false
        switch shortcut.problem {
        case .needsModifiers: message = nil
        case .reserved: message = String(localized: "\(Shortcut.name(of: keyCode)) already has a job while the lyrics are open. Choose another key.")
        case nil:
            succeeded = apply(shortcut)
            message = succeeded ? String(localized: "Done. Hold \(shortcut.label) to see the lyrics.")
                                : String(localized: "\(shortcut.label) is in use by another app")
        }
    }
}

struct ShortcutView: View {
    let model: PeekModel
    let recorder: ShortcutRecorder
    let close: () -> Void
    @State private var monitor: Any?

    var body: some View {
        let holding = Shortcut.symbols(for: recorder.held)
        VStack(spacing: 18) {
            Text("Press a new shortcut").font(.system(size: 20, weight: .semibold, design: .serif))
            HStack(spacing: 6) {
                ForEach(holding.isEmpty ? model.shortcut.caps : holding, id: \.self) { cap in
                    Text(cap)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(.primary.opacity(0.1), in: .rect(cornerRadius: 9))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.shortcut.label)
            Text(recorder.message ?? String(localized: "Hold at least two of ⌃ ⌥ ⇧ ⌘ and press another key."))
                .font(.system(size: 13))
                .foregroundStyle(recorder.message == nil || recorder.succeeded ? Color.secondary : Color.red)
                .multilineTextAlignment(.center)
                .frame(height: 34, alignment: .top)
            HStack {
                Button("Reset to \(Shortcut.standard.label)") {
                    recorder.hold(Shortcut.standard.modifiers)
                    recorder.press(Shortcut.standard.keyCode)
                    recorder.hold([])
                }
                .disabled(model.shortcut == .standard)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 380)
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
                recorder.hold(event.modifierFlags)
                // Return and Escape alone still work the buttons.
                guard event.type == .keyDown, !recorder.held.isEmpty else { return event }
                recorder.press(Int(event.keyCode))
                return nil
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
        .onExitCommand(perform: close)
    }
}
