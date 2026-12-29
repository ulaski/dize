// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// A slightly curved line, as if drawn with a pen.
nonisolated struct PenStroke: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.7))
            path.addCurve(
                to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.35),
                control1: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.minY),
                control2: CGPoint(x: rect.minX + rect.width * 0.65, y: rect.maxY * 1.1))
        }
    }
}

extension Color {
    static let pen = Color(red: 0.98, green: 0.72, blue: 0.2)
}

struct PeekView: View {
    let model: PeekModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if model.listening.status == .ready, let lyrics = model.listening.lyrics {
                lines(lyrics)
            } else {
                message
            }
            if let track = model.listening.track { PeekFooter(model: model, track: track, artworkSize: 40) }
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 28)
        .frame(width: 680, alignment: .leading)
        .background { PanelBackground(palette: model.listening.palette, radius: 26) }
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func lines(_ lyrics: SyncedLyrics) -> some View {
        LyricLines(model: model, lyrics: lyrics, range: model.visibleRange(count: 5, before: 3), size: 27, spacing: 16)
    }

    private var message: some View {
        Text(model.listening.status.message)
            .font(.system(size: 22, weight: .medium, design: .serif))
            .foregroundStyle(.white.opacity(0.9))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The song on the left, and on the right either the keys or what the last key did.
struct PeekFooter: View {
    let model: PeekModel
    let track: Track
    let artworkSize: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: track.artworkURL, size: artworkSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).fontWeight(.medium).foregroundStyle(.white)
                Text(track.artist)
            }
            .lineLimit(1)
            Spacer(minLength: 16)
            if let feedback = model.feedback {
                Text(feedback).foregroundStyle(Color.pen)
            } else if model.listening.status == .ready {
                HStack(spacing: 6) {
                    KeyCap(Shortcut.name(of: Shortcut.previousLine)); Text("previous line")
                    KeyCap(Shortcut.name(of: Shortcut.underline)).padding(.leading, 8); Text(model.selectedIsSaved ? "undo" : "underline")
                }
                .fixedSize()
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(.white.opacity(0.7))
    }
}

extension Listening.Status {
    var message: String {
        switch self {
        case .connecting: String(localized: "Connecting to Spotify. If macOS asks for permission, allow it.")
        case .notRunning: String(localized: "Spotify isn’t open.")
        case .needsPermission: String(localized: "Dize doesn’t have permission to use Spotify. You can allow it in System Settings › Privacy & Security › Automation.")
        case .silent: String(localized: "Nothing is playing right now.")
        case .notASong: String(localized: "What’s playing isn’t a song.")
        case .unreachable: String(localized: "Spotify didn’t respond. Try again in a moment.")
        case .loading, .ready: String(localized: "Looking for lyrics…")
        case .instrumental: String(localized: "This song is instrumental.")
        case .noSyncedLyrics: String(localized: "No synced lyrics found for this song.")
        case .offline: String(localized: "Couldn’t load the lyrics. Check your internet connection.")
        }
    }
}

/// A soft background made from the cover's colors.
struct AlbumBackdrop: View {
    let palette: ArtworkPalette

    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.55, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: palette.colors.map { Color(.sRGBLinear, red: $0.x, green: $0.y, blue: $0.z) })
        // Dark behind the text, with the color opening up towards the right.
        .overlay(LinearGradient(colors: [.black.opacity(0.5), .black.opacity(0.3), .clear],
                                startPoint: .leading, endPoint: .trailing))
    }
}

/// The background shared by the panels: the cover's colors, or plain dark without a cover.
struct PanelBackground: View {
    let palette: ArtworkPalette?
    let radius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay {
                ZStack {
                    Color.black.opacity(0.5)
                    if let palette { AlbumBackdrop(palette: palette).opacity(0.94).transition(.opacity) }
                }
                .clipShape(.rect(cornerRadius: radius, style: .continuous))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: palette)
            }
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }
}

/// The small lyrics that stay on screen. Draggable, with a close button on hover.
struct PinnedView: View {
    static let size = NSSize(width: 440, height: 172)

    let model: PeekModel
    /// Called while dragging, with `true` when the mouse is released.
    let drag: (Bool) -> Void
    let close: () -> Void
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.listening.status == .ready, let lyrics = model.listening.lyrics {
                LyricLines(model: model, lyrics: lyrics, range: model.visibleRange(count: 3, before: 1), size: 19, spacing: 12)
            } else {
                Text(model.listening.status.message)
                    .font(.system(size: 16, weight: .medium, design: .serif))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(4)
            }
            Spacer(minLength: 8)
            HStack(spacing: 12) {
                if let track = model.listening.track { Text(verbatim: "\(track.title) · \(track.artist)").lineLimit(1) }
                Spacer(minLength: 0)
                if let feedback = model.feedback { Text(feedback).foregroundStyle(Color.pen).fixedSize() }
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .padding(.bottom, 14)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background { PanelBackground(palette: model.listening.palette, radius: 18) }
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 3).onChanged { _ in drag(false) }.onEnded { _ in drag(true) })
        .overlay(alignment: .topTrailing) {
            if isHovering {
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(.black.opacity(0.45), in: .circle)
                    .padding(10)
            }
        }
        .onHover { isHovering = $0 }
        .environment(\.colorScheme, .dark)
    }
}

struct LyricLines: View {
    let model: PeekModel
    let lyrics: SyncedLyrics
    let range: Range<Int>
    let size: CGFloat
    let spacing: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(range, id: \.self) { index in
                PeekLine(
                    text: lyrics.lines[index].isBlank ? "♪" : lyrics.lines[index].text,
                    size: size,
                    emphasis: emphasis(index),
                    isSelected: index == model.selectedIndex,
                    isSaved: model.isSaved(lyrics.lines[index]))
                .anchorPreference(key: SelectionBounds.self, value: .bounds) { index == model.selectedIndex ? $0 : nil }
                .transition(.opacity)
            }
        }
        .overlayPreferenceValue(SelectionBounds.self, alignment: .topLeading) { bounds in
            GeometryReader { proxy in
                if let rect = bounds.map({ proxy[$0] }) {
                    // A single stroke: it glides to the new line when the selection changes instead of vanishing and reappearing.
                    PenStroke()
                        .stroke(Color.pen.opacity(0.9), style: .init(lineWidth: 2, lineCap: .round, dash: [1, 5]))
                        .frame(width: rect.width, height: size / 4)
                        .offset(x: rect.minX, y: rect.maxY + size / 4.5 - size / 4)
                        .opacity(model.selectedIsSaved ? 0 : 1)
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: model.selectedIndex)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.selectedIsSaved)
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: range)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.currentIndex)
    }

    private func emphasis(_ index: Int) -> Double {
        guard let current = model.currentIndex else { return 0.45 }
        return index == current ? 1 : index < current ? 0.62 : 0.45
    }
}

private struct SelectionBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

private struct PeekLine: View {
    let text: String
    let size: CGFloat
    let emphasis: Double
    let isSelected: Bool
    let isSaved: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .semibold, design: .serif))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(.white)
            // Not a translucent color: animating that redraws the text for every frame.
            .opacity(isSelected ? max(emphasis, 0.85) : emphasis)
            .overlay(alignment: .bottom) {
                PenStroke()
                    .trim(from: 0, to: isSaved ? 1 : 0)
                    .stroke(Color.pen, style: .init(lineWidth: size / 9, lineCap: .round))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: isSaved)
                    .frame(height: size / 4)
                    .offset(y: size / 4.5)
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct KeyCap: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 6)
            .frame(minWidth: 21, minHeight: 21)
            .background(.primary.opacity(0.12), in: .rect(cornerRadius: 5))
            .foregroundStyle(.primary)
    }
}

struct Artwork: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(.quaternary)
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.16))
        .accessibilityHidden(true)
    }
}
