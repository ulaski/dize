// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

enum NotchStage { case closed, target, line, expanded, encounter }

struct EncounterCard: Equatable {
    let lines: [String]
    let message: String
}

@Observable
final class NotchState {
    fileprivate(set) var stage = NotchStage.closed
    /// The physical notch, or a stand-in of the same size on screens without one.
    fileprivate(set) var size = CGSize(width: 208, height: 38)
    fileprivate(set) var isPhysical = true
    /// Fits the song's lines, so the shape doesn't change width with every line.
    var lineWidth: CGFloat = 400
    var isHovering = false
    /// The mouse is over the lyrics: fade so that whatever is underneath can be seen and clicked.
    var isFaded = false
    /// Out of the way of a system indicator in the same spot.
    fileprivate(set) var isAside = false
    var encounter: EncounterCard?

    static let lineFont: CGFloat = 18

    #if DEBUG
    /// For drawing the notch in a picture instead of on the screen.
    func preview(_ stage: NotchStage) { self.stage = stage }
    #endif

    func shapeSize(isReady: Bool) -> CGSize {
        switch stage {
        case .closed: size
        case .target: CGSize(width: 400, height: size.height + 42)
        case .line: CGSize(width: isReady && !isHovering ? lineWidth : max(lineWidth, 400), height: size.height + 42)
        case .expanded: CGSize(width: 640, height: size.height + (isReady ? 286 : 128))
        case .encounter: CGSize(width: 480, height: size.height + 52 + 38 * CGFloat(min(encounter?.lines.count ?? 1, 3)))
        }
    }

    /// Wide enough for nine lines out of ten, and for the longest one once it is scaled down.
    static func lineWidth(for lyrics: SyncedLyrics) -> CGFloat {
        let base = NSFont.systemFont(ofSize: lineFont, weight: .semibold)
        let font = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: lineFont) } ?? base
        let widths = lyrics.lines.map { ($0.text as NSString).size(withAttributes: [.font: font]).width }.sorted()
        guard let longest = widths.last else { return 400 }
        return min(max(max(widths[(widths.count - 1) * 9 / 10], longest * 0.7) + 52, 320), 560).rounded()
    }
}

/// Draws the lyrics around the notch. The drawing never takes clicks; only an invisible handle
/// exactly on the notch does, where nothing else can be clicked anyway.
final class NotchPresenter {
    let state = NotchState()
    var onDrag: (_ ended: Bool) -> Void = { _ in }
    var onClick: () -> Void = {}
    private let model: PeekModel
    private var returning: Task<Void, Never>?

    static let canvas = NSSize(width: 720, height: 420)

    private(set) lazy var panel: NSPanel = {
        let panel = NSPanel.overlay(size: Self.canvas, content: NotchView(model: model, notch: state))
        panel.ignoresMouseEvents = true
        return panel
    }()

    private(set) lazy var handle: NSPanel = {
        let panel = NSPanel.overlay(size: state.size, content: NotchHandle(
            drag: { [weak self] in self?.onDrag($0) }, click: { [weak self] in self?.onClick() }))
        // Set explicitly, otherwise clicks fall through the transparent content.
        panel.ignoresMouseEvents = false
        return panel
    }()

    init(model: PeekModel) { self.model = model }

    /// Lays the view out once so that even the first opening is animated.
    func prepare() { panel.contentView?.layoutSubtreeIfNeeded() }

    func show(_ stage: NotchStage, withHandle showsHandle: Bool, on screen: NSScreen) {
        if stage == .target || (state.stage == .closed && stage != .closed && !handle.isVisible) { place(on: screen) }
        if state.stage != stage {
            state.stage = stage
            if stage == .closed {
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(450))
                    if let self, self.state.stage == .closed { self.panel.orderOut(nil) }
                }
            } else {
                panel.orderFrontRegardless()
                NotchSpace.shared.add(panel)
            }
        }
        if showsHandle != handle.isVisible {
            if showsHandle { handle.orderFrontRegardless() } else { handle.orderOut(nil) }
        }
    }

    /// Makes room for the volume indicator, which shows up under the notch too.
    func stepAside(for duration: TimeInterval = 2) {
        state.isAside = true
        returning?.cancel()
        returning = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled { self?.state.isAside = false }
        }
    }

    /// Tells whether the mouse is on the notch itself or on the drawing around it.
    func track(_ mouse: NSPoint, isReady: Bool) {
        let isHovering = handle.isVisible && handle.frame.contains(mouse)
        let shape = state.shapeSize(isReady: isReady)
        let drawing = NSRect(x: panel.frame.midX - shape.width / 2, y: panel.frame.maxY - shape.height, width: shape.width, height: shape.height)
        let isFaded = state.stage == .line && !isHovering && drawing.contains(mouse)
        if isHovering != state.isHovering { state.isHovering = isHovering }
        if isFaded != state.isFaded { state.isFaded = isFaded }
    }

    private func place(on screen: NSScreen) {
        let notch = screen.notch
        if state.size != notch.size { state.size = notch.size }
        state.isPhysical = screen.safeAreaInsets.top > 0
        panel.setFrameOrigin(NSPoint(x: notch.midX - Self.canvas.width / 2, y: screen.frame.maxY - Self.canvas.height))
        handle.setFrame(notch.integral, display: false)
    }
}

private struct NotchHandle: View {
    let drag: (_ ended: Bool) -> Void
    let click: () -> Void

    var body: some View {
        Color.clear.contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 3).onChanged { _ in drag(false) }.onEnded { _ in drag(true) })
            .onTapGesture(perform: click)
    }
}

extension NSScreen {
    static func containing(_ point: NSPoint) -> NSScreen {
        // The top edge of the screen counts too: the mouse rests there when pushed up.
        screens.first { NSMouseInRect(point, $0.frame, false) } ?? main ?? screens[0]
    }

    var notch: NSRect {
        var size = NSSize(width: 208, height: max(frame.maxY - visibleFrame.maxY, 24))
        if safeAreaInsets.top > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea {
            size = NSSize(width: right.minX - left.maxX, height: safeAreaInsets.top)
        }
        return NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height)
    }
}

/// Black, flush with the top of the screen, with shoulders that curve outwards into the edge.
nonisolated struct NotchShape: Shape {
    static let shoulder: CGFloat = 9
    var shoulder: CGFloat
    var corner: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(shoulder, corner) }
        set { (shoulder, corner) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let body = rect.insetBy(dx: Self.shoulder, dy: 0)
        return Path { path in
            path.move(to: CGPoint(x: body.minX - shoulder, y: body.minY))
            path.addQuadCurve(to: CGPoint(x: body.minX, y: body.minY + shoulder), control: CGPoint(x: body.minX, y: body.minY))
            path.addLine(to: CGPoint(x: body.minX, y: body.maxY - corner))
            path.addQuadCurve(to: CGPoint(x: body.minX + corner, y: body.maxY), control: CGPoint(x: body.minX, y: body.maxY))
            path.addLine(to: CGPoint(x: body.maxX - corner, y: body.maxY))
            path.addQuadCurve(to: CGPoint(x: body.maxX, y: body.maxY - corner), control: CGPoint(x: body.maxX, y: body.maxY))
            path.addLine(to: CGPoint(x: body.maxX, y: body.minY + shoulder))
            path.addQuadCurve(to: CGPoint(x: body.maxX + shoulder, y: body.minY), control: CGPoint(x: body.maxX, y: body.minY))
            path.closeSubpath()
        }
    }
}

struct NotchView: View {
    let model: PeekModel
    let notch: NotchState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isReady: Bool { model.listening.status == .ready && model.listening.lyrics != nil }

    var body: some View {
        let size = notch.shapeSize(isReady: isReady), isOpen = notch.stage != .closed
        let shape = NotchShape(shoulder: isOpen ? NotchShape.shoulder : 0, corner: isOpen ? 20 : 10)
        content
            .padding(.top, notch.size.height)
            .frame(width: size.width + 2 * NotchShape.shoulder, height: size.height, alignment: .top)
            .background { background(height: size.height) }
            .clipShape(shape)
            .overlay {
                shape.stroke(Color.pen, style: .init(lineWidth: 2, dash: [5, 5])).opacity(notch.stage == .target ? 1 : 0)
            }
            .shadow(color: .black.opacity(isOpen ? 0.35 : 0), radius: 14, y: 6)
            // Without a physical notch there is nothing for the closed shape to hide behind.
            .opacity(!isOpen && !notch.isPhysical || notch.isAside && notch.stage != .expanded ? 0 : notch.isFaded ? 0.12 : notch.stage == .target ? 0.7 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: notch.stage)
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: size)
            .animation(.easeOut(duration: 0.15), value: notch.isFaded)
            .animation(.easeOut(duration: notch.isAside ? 0.1 : 0.3), value: notch.isAside)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
    }

    /// Black next to the notch, so the two look like one piece, with the album's colors below it.
    private func background(height: CGFloat) -> some View {
        ZStack {
            Color.black
            if let palette = model.listening.palette, notch.stage != .closed {
                AlbumBackdrop(palette: palette)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: notch.size.height / height), .init(color: .black, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder private var content: some View {
        ZStack(alignment: .top) {
            switch notch.stage {
            case .closed, .target: EmptyView()
            case .line: line.frame(height: 40).transition(.opacity)
            case .expanded: expanded.frame(width: 640, alignment: .leading).transition(.opacity)
            case .encounter:
                if let card = notch.encounter {
                    EncounterText(card: card, size: 19).padding(.horizontal, 28).padding(.top, 12)
                        .frame(width: 480, alignment: .leading).transition(.opacity)
                }
            }
        }
    }

    @ViewBuilder private var line: some View {
        if notch.isHovering {
            Text("Drag to move · Click to close").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.85))
        } else if model.saveFailed, let feedback = model.feedback {
            note(feedback)
        } else if isReady, let lyrics = model.listening.lyrics {
            NotchLine(model: model, lyrics: lyrics, maxWidth: notch.lineWidth - 44)
        } else {
            note(model.listening.status.message)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
            .frame(width: max(notch.lineWidth, 400) - 36)
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isReady, let lyrics = model.listening.lyrics {
                LyricLines(model: model, lyrics: lyrics, range: model.visibleRange(count: 5, before: 3), size: 23, spacing: 14)
            } else {
                Text(model.listening.status.message)
                    .font(.system(size: 18, weight: .medium, design: .serif)).foregroundStyle(.white.opacity(0.9)).lineLimit(2)
            }
            Spacer(minLength: 12)
            if let track = model.listening.track { PeekFooter(model: model, track: track, artworkSize: 34) }
        }
        .padding(.horizontal, 30)
        .padding(.top, 14)
        .padding(.bottom, 18)
        .frame(height: isReady ? 286 : 128, alignment: .top)
    }
}

/// The single line in the notch. Lines slide in the direction the song moves, and backwards with J;
/// the stroke stays put and only changes its length.
private struct NotchLine: View {
    let model: PeekModel
    let lyrics: SyncedLyrics
    let maxWidth: CGFloat
    @State private var widths: [Int: CGFloat] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Before the first line there is nothing sung yet: -1 shows a note.
        let current = model.lineIndex ?? -1
        let line = lyrics.lines.indices.contains(current) ? lyrics.lines[current] : nil
        let isBlank = line?.isBlank ?? true, isSaved = line.map(model.isSaved) ?? false
        ZStack {
            // The neighbors wait invisibly on either side, so a change is a plain slide.
            ForEach(max(current - 2, -1)..<min(current + 3, lyrics.lines.count), id: \.self) { index in
                Text(index < 0 || lyrics.lines[index].isBlank ? "♪" : lyrics.lines[index].text)
                    .font(.system(size: NotchState.lineFont, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[index] = $0 }
                    .frame(maxWidth: maxWidth)
                    .offset(y: reduceMotion ? 0 : CGFloat(index - current) * 13)
                    .opacity(index == current ? 1 : 0)
            }
        }
        .animation(.smooth(duration: 0.3), value: current)
        .overlay(alignment: .bottom) {
            ZStack {
                PenStroke().stroke(Color.pen.opacity(0.9), style: .init(lineWidth: 1.6, lineCap: .round, dash: [1, 4.5]))
                    .opacity(isBlank || isSaved ? 0 : 1)
                PenStroke().trim(from: 0, to: isSaved ? 1 : 0).stroke(Color.pen, style: .init(lineWidth: 2.2, lineCap: .round))
            }
            .frame(width: widths[current] ?? 0, height: 5)
            .offset(y: 4)
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: widths[current])
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: isSaved)
            .animation(.easeOut(duration: 0.2), value: isBlank)
        }
    }
}
