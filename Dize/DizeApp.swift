// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import ServiceManagement
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

@main
struct DizeApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("Dize", image: "MenuIcon") {
            MenuContent(delegate: delegate)
        }
    }
}

private struct MenuContent: View {
    let delegate: AppDelegate

    var body: some View {
        if let track = delegate.listening.track {
            Text(verbatim: "\(track.title) · \(track.artist)")
            Divider()
        }
        if delegate.hotKeyFailed {
            Text("\(delegate.shortcut.label) is in use by another app")
        } else {
            Text("Hold \(delegate.shortcut.label) for lyrics")
        }
        Button("Open Collection") { delegate.showCollection() }
        Button("Export as Markdown…") { delegate.exportMarkdown() }
        Divider()
        if let peek = delegate.peek {
            Toggle("Keep Lyrics on Screen", isOn: Binding(get: { peek.model.isPinned }, set: { peek.setPinned($0) }))
            Toggle("Show Lyrics in the Notch", isOn: Binding(get: { peek.model.isInNotch }, set: { peek.setInNotch($0) }))
        }
        Button("Change Shortcut…") { delegate.showShortcut() }
        Toggle("Show Underlined Lines When They Come Up", isOn: Binding(get: { delegate.showsEncounters }, set: { delegate.showsEncounters = $0 }))
        Toggle("Open at Login", isOn: Binding(get: { delegate.startsAtLogin }, set: { delegate.setStartsAtLogin($0) }))
        Divider()
        Button("Quit Dize") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

@Observable
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let listening = Listening()
    private(set) var hotKeyFailed = false
    @ObservationIgnored private var store: LineStore?
    private(set) var peek: PeekController?
    private(set) var startsAtLogin = SMAppService.mainApp.status == .enabled
    var showsEncounters = UserDefaults.standard.object(forKey: "showsEncounters") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showsEncounters, forKey: "showsEncounters")
            encounters?.isEnabled = showsEncounters
        }
    }
    @ObservationIgnored private var encounters: EncounterController?
    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private var shortcutWindow: NSWindow?

    var shortcut: Shortcut { peek?.model.shortcut ?? .standard }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Tests run inside the app; keep them away from the real collection and shortcut.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        do {
            let store = try LineStore()
            self.store = store
            let peek = PeekController(model: PeekModel(listening: listening, store: store))
            self.peek = peek
            hotKeyFailed = !peek.start()
            encounters = EncounterController(listening: listening, store: store, isBusy: { peek.isShowing },
                                             showInNotch: { peek.showEncounter($0, for: $1) })
            encounters?.isEnabled = showsEncounters
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = String(localized: "The collection couldn’t be opened")
            alert.runModal()
            return NSApp.terminate(nil)
        }
        listening.start()
        if !wasOpenedAtLogin { showCollection() }
    }

    /// When opened at login, waits quietly in the menu bar instead of showing the window.
    private var wasOpenedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    func setStartsAtLogin(_ isOn: Bool) {
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSAlert(error: error).runModal()
        }
        startsAtLogin = SMAppService.mainApp.status == .enabled
        if isOn, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showCollection()
        return false
    }

    func showCollection() {
        guard let store else { return }
        if window == nil {
            let host = NSHostingController(rootView: CollectionView(listening: listening) { [weak self] in self?.shortcut ?? .standard }.modelContainer(store.container))
            host.sceneBridgingOptions = .all
            let window = NSWindow(contentViewController: host)
            window.setContentSize(NSSize(width: 720, height: 620))
            window.isReleasedWhenClosed = false
            // Open on the desktop you are on, not on the one where it was last open.
            window.collectionBehavior = .moveToActiveSpace
            window.center()
            window.setFrameAutosaveName("Collection")
            self.window = window
        }
        // Bring the window here first: activating first could jump to the desktop it was left on.
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func showShortcut() {
        guard let peek else { return }
        shortcutWindow?.close()
        let recorder = ShortcutRecorder { [weak self] shortcut in
            let isSet = peek.setShortcut(shortcut)
            self?.hotKeyFailed = false
            // Setting it also turned it on; stay quiet until this window is done.
            peek.pauseShortcut()
            return isSet
        }
        let window = NSWindow(contentViewController: NSHostingController(
            rootView: ShortcutView(model: peek.model, recorder: recorder) { [weak self] in self?.shortcutWindow?.close() }))
        window.title = String(localized: "Shortcut")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        window.center()
        shortcutWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowDidBecomeKey(_ notification: Notification) { peek?.pauseShortcut() }

    /// Also covers closing the window.
    func windowDidResignKey(_ notification: Notification) { hotKeyFailed = peek?.resumeShortcut() == false }

    func exportMarkdown() {
        guard let store else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = String(localized: "My Underlines") + ".md"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let lines = try store.container.mainContext.fetch(FetchDescriptor<SavedLine>())
            try MarkdownExport.text(for: lines).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
