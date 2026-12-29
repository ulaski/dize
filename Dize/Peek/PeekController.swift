import AppKit
import Carbon
import SwiftUI

/// Shows the lyrics in the middle while ⌃⌥L is held and hides them on release. A tap keeps
/// the lyrics open in the corner, a second tap closes them. The panels never take focus.
final class PeekController {
    static let tapLimit: TimeInterval = 0.3

    let model: PeekModel
    private let isStillHeld: () -> Bool
    private var holdKey: HotKey?
    private var actionKeys: [HotKey] = []
    private var loop: Task<Void, Never>?
    private var pressedAt: Date?
    private var lastRefresh = Date.distantPast

    private(set) lazy var panel: NSPanel = {
        let panel = NSPanel.overlay(size: NSSize(width: 740, height: 460), content: PeekView(model: model))
        panel.ignoresMouseEvents = true
        return panel
    }()

    private(set) lazy var pinnedPanel: NSPanel = {
        let panel = NSPanel.overlay(size: PinnedView.size, content: PinnedView(model: model) { [weak self] in self?.setPinned(false) })
        panel.isMovableByWindowBackground = true
        panel.hasShadow = true
        return panel
    }()

    init(model: PeekModel, isStillHeld: @escaping () -> Bool = { NSEvent.modifierFlags.contains([.control, .option]) }) {
        self.model = model
        self.isStillHeld = isStillHeld
    }

    var isShowing: Bool { pressedAt != nil || model.isPinned }

    /// Returns `false` if the shortcut could not be registered.
    func start() -> Bool {
        holdKey = HotKey(keyCode: kVK_ANSI_L) { [weak self] phase in
            phase == .pressed ? self?.press() : self?.release()
        }
        return holdKey != nil
    }

    func stop() {
        pressedAt = nil
        panel.fadeOut()
        setPinned(false)
        holdKey?.unregister()
        holdKey = nil
    }

    func setPinned(_ isPinned: Bool) {
        guard isPinned != model.isPinned else { return }
        model.isPinned = isPinned
        if isPinned {
            placePinnedPanel()
            pinnedPanel.fadeIn()
            if pressedAt == nil { model.begin() }
        } else {
            savePinnedPosition()
            pinnedPanel.fadeOut()
        }
        updateLoop()
    }

    private func press() {
        guard pressedAt == nil else { return }
        pressedAt = .now
        lastRefresh = .distantPast
        model.begin()
        // While pinned, a tap means close; don't flash the big panel for nothing.
        if !model.isPinned { showPeek() }
        updateLoop()
    }

    private func release() {
        guard let start = pressedAt else { return }
        pressedAt = nil
        panel.fadeOut()
        if Date.now.timeIntervalSince(start) < Self.tapLimit { setPinned(!model.isPinned) }
        updateLoop()
    }

    private func updateLoop() {
        guard isShowing else {
            loop?.cancel()
            loop = nil
            actionKeys.forEach { $0.unregister() }
            actionKeys = []
            return
        }
        guard loop == nil else { return }
        // J and K are taken only while the lyrics are open; otherwise they are left to other apps.
        actionKeys = [
            HotKey(keyCode: kVK_ANSI_J) { [weak self] in if $0 == .pressed { self?.model.selectPrevious() } },
            HotKey(keyCode: kVK_ANSI_K) { [weak self] in if $0 == .pressed { self?.model.toggleSelected() } },
        ].compactMap(\.self)
        loop = Task { [weak self] in
            while !Task.isCancelled, let self {
                self.step()
                try? await Task.sleep(for: .milliseconds(self.pressedAt == nil ? 150 : 60))
            }
        }
    }

    private func step() {
        if let pressedAt {
            let held = Date.now.timeIntervalSince(pressedAt)
            // If the release event is missed, don't leave the panel stuck on screen.
            if held > Self.tapLimit + 0.05, !isStillHeld() { return release() }
            if held > Self.tapLimit, !panel.isVisible { showPeek() }
        }
        // Refresh the position now and then to catch scrubbing within the song.
        if Date.now.timeIntervalSince(lastRefresh) > (pressedAt == nil ? 5 : 2) {
            lastRefresh = .now
            Task { await model.listening.refresh() }
        }
        model.tick()
    }

    private func showPeek() {
        let area = NSScreen.withMouse.visibleFrame
        panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.midY - panel.frame.height / 2))
        panel.fadeIn()
    }

    // MARK: - Position of the corner panel

    private static let positionKey = "köşedeki sözlerin yeri"

    private func placePinnedPanel() {
        if let saved = UserDefaults.standard.string(forKey: Self.positionKey) {
            let frame = NSRect(origin: NSPointFromString(saved), size: PinnedView.size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(frame) }) {
                return pinnedPanel.setFrameOrigin(frame.origin)
            }
        }
        let area = NSScreen.withMouse.visibleFrame
        pinnedPanel.setFrameOrigin(NSPoint(x: area.maxX - PinnedView.size.width - 20, y: area.minY + 20))
    }

    private func savePinnedPosition() {
        UserDefaults.standard.set(NSStringFromPoint(pinnedPanel.frame.origin), forKey: Self.positionKey)
    }
}

extension NSScreen {
    static var withMouse: NSScreen {
        screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? main ?? screens[0]
    }
}

extension NSPanel {
    /// A panel that never takes focus and appears on every desktop and above full-screen apps.
    static func overlay(size: NSSize, content: some View) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: content)
        return panel
    }

    func fadeIn(_ duration: TimeInterval = 0.1) {
        if !isVisible { alphaValue = 0 }
        orderFrontRegardless()
        fade(to: 1, duration)
    }

    func fadeOut(_ duration: TimeInterval = 0.14) {
        guard isVisible else { return }
        fade(to: 0, duration)
    }

    private func fade(to alpha: CGFloat, _ duration: TimeInterval) {
        identifier = NSUserInterfaceItemIdentifier(alpha == 0 ? "closing" : "open")
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = alpha
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // If it was reopened while fading out, keep it on screen.
                guard let self, self.identifier?.rawValue == "closing" else { return }
                self.orderOut(nil)
            }
        }
    }
}
