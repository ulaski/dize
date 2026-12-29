// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon
import SwiftUI

/// Shows the lyrics while the shortcut (⌃⌥L unless changed) is held and hides them on release. A tap keeps them on screen, a
/// second tap closes them. The key decides how much is shown, dragging decides where: the lyrics
/// either float freely or live in the notch. The panels never take focus.
final class PeekController {
    static let tapLimit: TimeInterval = 0.3

    let model: PeekModel
    let notch: NotchPresenter
    /// Messages such as "Nothing is playing" leave the notch after this long.
    var messageLifetime: TimeInterval = 4
    private let isStillHeld: (() -> Bool)?
    private let mouseLocation: () -> NSPoint
    private let defaults: UserDefaults
    /// Where inside the panel the mouse grabbed it.
    private var dragGrip: NSPoint?
    private var isNearNotch = false
    private var lastStatus: Listening.Status?
    private var statusSince = Date.distantPast
    private var measuredLyrics: String?
    private var holdKey: HotKey?
    private var volume: VolumeWatcher?
    private var actionKeys: [HotKey] = []
    private var loop: Task<Void, Never>?
    private var pressedAt: Date?
    private var lastRefresh = Date.distantPast

    private(set) lazy var panel: NSPanel = {
        let panel = NSPanel.overlay(size: NSSize(width: 740, height: 460), sleepsWhenHidden: true, content: PeekView(model: model))
        panel.ignoresMouseEvents = true
        return panel
    }()

    private(set) lazy var pinnedPanel: NSPanel = {
        let panel = NSPanel.overlay(size: PinnedView.size, sleepsWhenHidden: true, content: PinnedView(
            model: model,
            drag: { [weak self] in self?.drag(ended: $0) },
            close: { [weak self] in self?.setPinned(false) }))
        panel.hasShadow = true
        return panel
    }()

    init(model: PeekModel, defaults: UserDefaults = .standard,
         mouseLocation: @escaping () -> NSPoint = { NSEvent.mouseLocation },
         isStillHeld: (() -> Bool)? = nil) {
        self.model = model
        self.defaults = defaults
        self.mouseLocation = mouseLocation
        self.isStillHeld = isStillHeld
        notch = NotchPresenter(model: model)
        model.isInNotch = defaults.bool(forKey: Self.notchKey)
        model.shortcut = Shortcut(in: defaults) ?? .standard
        notch.onDrag = { [weak self] in self?.drag(ended: $0) }
        notch.onClick = { [weak self] in self?.setPinned(false) }
    }

    var isShowing: Bool { pressedAt != nil || model.isPinned }

    /// Returns `false` if the shortcut could not be registered.
    func start() -> Bool {
        notch.prepare()
        volume = VolumeWatcher { [weak self] in self?.notch.stepAside() }
        return resumeShortcut()
    }

    /// Returns `false` and keeps the old shortcut if the new one could not be registered.
    func setShortcut(_ shortcut: Shortcut) -> Bool {
        let old = model.shortcut
        model.shortcut = shortcut
        guard resumeShortcut() else {
            model.shortcut = old
            _ = resumeShortcut()
            return false
        }
        shortcut.save(in: defaults)
        if !actionKeys.isEmpty { registerActionKeys() }
        return true
    }

    /// While a new shortcut is being recorded, pressing the old one must not open the lyrics.
    func pauseShortcut() {
        holdKey?.unregister()
        holdKey = nil
    }

    @discardableResult
    func resumeShortcut() -> Bool {
        pauseShortcut()
        holdKey = HotKey(keyCode: model.shortcut.keyCode, modifiers: model.shortcut.carbonModifiers) { [weak self] phase in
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
        statusSince = .now
        if !isPinned {
            pinnedPanel.fadeOut()
        } else {
            if pressedAt == nil { model.begin() }
            if !model.isInNotch { showPinnedPanel() }
        }
        updateNotch()
        updateLoop()
    }

    /// Moves the lyrics into the notch or back out of it, and shows them so the change is visible.
    func setInNotch(_ isInNotch: Bool) {
        guard isInNotch != model.isInNotch else { return }
        model.isInNotch = isInNotch
        defaults.set(isInNotch, forKey: Self.notchKey)
        statusSince = .now
        if isInNotch {
            pinnedPanel.fadeOut()
            setPinned(true)
        } else if model.isPinned {
            showPinnedPanel()
        }
        updateNotch()
    }

    /// Shows an old underline in the notch if that is where the lyrics live.
    func showEncounter(_ card: EncounterCard, for duration: TimeInterval) -> Bool {
        guard model.isInNotch else { return false }
        notch.state.encounter = card
        updateNotch()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, self.notch.state.encounter == card else { return }
            self.updateNotch(endingEncounter: true)
        }
        return true
    }

    private func press() {
        guard pressedAt == nil else { return }
        pressedAt = .now
        lastRefresh = .distantPast
        model.begin()
        // While pinned, a tap means close; don't flash the big panel for nothing.
        if !model.isPinned, !model.isInNotch { showPeek() }
        updateNotch(endingEncounter: true)
        updateLoop()
    }

    private func release() {
        guard let start = pressedAt else { return }
        pressedAt = nil
        panel.fadeOut()
        if Date.now.timeIntervalSince(start) < Self.tapLimit { setPinned(!model.isPinned) }
        updateNotch()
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
        registerActionKeys()
        loop = Task { [weak self] in
            while !Task.isCancelled, let self {
                self.step()
                try? await Task.sleep(for: .milliseconds(self.pressedAt == nil ? 150 : 60))
            }
        }
    }

    /// J and K are taken only while the lyrics are open; otherwise they are left to other apps.
    private func registerActionKeys() {
        actionKeys.forEach { $0.unregister() }
        let modifiers = model.shortcut.carbonModifiers
        actionKeys = [
            HotKey(keyCode: Shortcut.previousLine, modifiers: modifiers) { [weak self] in if $0 == .pressed { self?.model.selectPrevious() } },
            HotKey(keyCode: Shortcut.underline, modifiers: modifiers) { [weak self] in if $0 == .pressed { self?.model.toggleSelected() } },
        ].compactMap(\.self)
    }

    private func step() {
        if let pressedAt {
            let held = Date.now.timeIntervalSince(pressedAt)
            // If the release event is missed, don't leave the panel stuck on screen.
            if held > Self.tapLimit + 0.05, !(isStillHeld?() ?? NSEvent.modifierFlags.contains(model.shortcut.modifiers)) { return release() }
            if held > Self.tapLimit, !model.isInNotch, !panel.isVisible { showPeek() }
        }
        // Refresh the position now and then to catch scrubbing within the song.
        if Date.now.timeIntervalSince(lastRefresh) > (pressedAt == nil ? 5 : 2) {
            lastRefresh = .now
            Task { await model.listening.refresh() }
        }
        model.tick()
        updateNotch()
        notch.track(mouseLocation(), isReady: model.listening.status == .ready)
    }

    // MARK: - The notch

    /// What the notch shows always follows from the current state, so it can't get stuck halfway.
    private var notchStage: NotchStage {
        if isNearNotch { return .target }
        guard model.isInNotch else { return .closed }
        if let pressedAt { return Date.now.timeIntervalSince(pressedAt) > Self.tapLimit ? .expanded : .line }
        if !model.isPinned { return notch.state.encounter == nil ? .closed : .encounter }
        let hasSomethingToSay = model.listening.status == .ready || Date.now.timeIntervalSince(statusSince) < messageLifetime
        return hasSomethingToSay || notch.state.isHovering ? .line : .closed
    }

    private func updateNotch(endingEncounter: Bool = false) {
        if model.listening.status != lastStatus {
            lastStatus = model.listening.status
            statusSince = .now
        }
        if let lyrics = model.listening.lyrics, let uri = model.listening.track?.uri, uri != measuredLyrics {
            measuredLyrics = uri
            notch.state.lineWidth = NotchState.lineWidth(for: lyrics)
        }
        if endingEncounter { notch.state.encounter = nil }
        let stage = notchStage
        model.isCompact = stage == .line
        // Hiding the handle in the middle of a drag would cut the drag short.
        let isDraggedByHandle = dragGrip != nil && notch.handle.isVisible
        notch.show(stage, withHandle: (model.isInNotch && model.isPinned) || isDraggedByHandle, on: .containing(mouseLocation()))
    }

    private func showPeek() {
        let area = NSScreen.withMouse.visibleFrame
        panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.midY - panel.frame.height / 2))
        panel.fadeIn()
    }

    // MARK: - Position of the free panel

    private static let positionKey = "panelPosition"
    private static let notchKey = "lyricsInNotch"

    private func showPinnedPanel() {
        placePinnedPanel()
        pinnedPanel.fadeIn()
    }

    private func placePinnedPanel() {
        if let saved = defaults.string(forKey: Self.positionKey) {
            let frame = NSRect(origin: NSPointFromString(saved), size: PinnedView.size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(frame) }) {
                return pinnedPanel.setFrameOrigin(frame.origin)
            }
        }
        let area = NSScreen.withMouse.visibleFrame
        pinnedPanel.setFrameOrigin(NSPoint(x: area.maxX - PinnedView.size.width - 20, y: area.minY + 20))
    }

    /// Moves the lyrics with the mouse. Near the notch they snap into it, pulled down they come out.
    private func drag(ended: Bool) {
        let mouse = mouseLocation(), screen = NSScreen.containing(mouse), size = PinnedView.size
        if model.isInNotch {
            guard mouse.y < screen.notch.minY - 20 else { return }
            model.isInNotch = false
            dragGrip = NSPoint(x: size.width / 2, y: size.height - 24)
            pinnedPanel.fadeIn()
        }
        let grip = dragGrip ?? NSPoint(x: mouse.x - pinnedPanel.frame.minX, y: mouse.y - pinnedPanel.frame.minY)
        dragGrip = grip
        let area = screen.visibleFrame, wanted = NSRect(x: mouse.x - grip.x, y: mouse.y - grip.y, width: size.width, height: size.height)
        let origin = NSPoint(x: min(max(wanted.minX, area.minX), area.maxX - size.width),
                             y: min(max(wanted.minY, area.minY), area.maxY - size.height))
        pinnedPanel.setFrameOrigin(origin)
        isNearNotch = wanted.maxY > area.maxY - 20 && abs(wanted.midX - area.midX) < 160
            || mouse.y > screen.notch.minY - 70 && abs(mouse.x - area.midX) < 200
        if ended {
            if isNearNotch {
                model.isInNotch = true
                statusSince = .now
                pinnedPanel.fadeOut()
            } else {
                defaults.set(NSStringFromPoint(origin), forKey: Self.positionKey)
            }
            defaults.set(model.isInNotch, forKey: Self.notchKey)
            isNearNotch = false
            dragGrip = nil
        }
        updateNotch()
    }
}

extension NSScreen {
    static var withMouse: NSScreen {
        screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? main ?? screens[0]
    }
}

/// These panels never take focus, so to macOS every click on them is a "first click", which is
/// swallowed unless the view asks for it.
private final class OverlayHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Allowed to cover the menu bar, which the notch needs.
private final class OverlayPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// SwiftUI keeps updating and animating a hidden window. When this is set, the content exists only while the panel is on screen.
    var makeContent: (() -> NSView)?

    override func orderFrontRegardless() {
        if let makeContent, !isVisible { contentView = makeContent() }
        super.orderFrontRegardless()
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        if makeContent != nil { contentView = NSView() }
    }
}

extension NSPanel {
    /// A panel that never takes focus and appears on every desktop and above full-screen apps.
    static func overlay(size: NSSize, sleepsWhenHidden: Bool = false, content: some View) -> NSPanel {
        let panel = OverlayPanel(contentRect: NSRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        if sleepsWhenHidden {
            panel.makeContent = { OverlayHostingView(rootView: content) }
        } else {
            panel.contentView = OverlayHostingView(rootView: content)
        }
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
