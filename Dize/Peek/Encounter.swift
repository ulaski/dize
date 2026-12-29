import AppKit
import SwiftData
import SwiftUI

/// Eskiden altını çizdiğin satır şarkıda gelince kısacık gösterir. Sürekli Spotify'ı
/// yoklamaz: sıradaki satırın saniyesine kadar uyur, uyanınca konumu bir kez doğrular.
final class EncounterController {
    private let listening: Listening
    private let store: LineStore
    private let isBusy: () -> Bool
    private var waiting: Task<Void, Never>?
    private var isVerifying = false
    private var lastShown: [PersistentIdentifier: Date] = [:]
    private(set) var panel: NSPanel?

    var isEnabled = true { didSet { reschedule() } }

    init(listening: Listening, store: LineStore, isBusy: @escaping () -> Bool) {
        self.listening = listening
        self.store = store
        self.isBusy = isBusy
        listening.didRefresh = { [weak self] in self?.reschedule() }
    }

    func reschedule() {
        guard !isVerifying else { return }
        waiting?.cancel()
        waiting = nil
        guard isEnabled, listening.isPlaying, next() != nil else { return }
        waiting = Task { [weak self] in
            while !Task.isCancelled, let self, self.listening.isPlaying, let line = self.next() {
                let delay = line.time - self.listening.position
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled else { return }
                    self.isVerifying = true
                    await self.listening.refresh()
                    self.isVerifying = false
                    // Bu arada ileri geri sarıldıysa yeniden hesapla.
                    guard self.listening.track?.uri == line.trackURI,
                          abs(self.listening.position - line.time) < 2 else { continue }
                }
                self.lastShown[line.persistentModelID] = .now
                if !self.isBusy(), !self.listening.wasJustRequested { self.show(line) }
            }
        }
    }

    private func next() -> SavedLine? {
        guard let track = listening.track else { return nil }
        return Self.next(in: store.passages(trackURI: track.uri), position: listening.position, now: .now) { lastShown[$0.persistentModelID] }
    }

    /// Sıradaki karşılaşma. Aynı gün çizilenler ve bugün zaten gösterilenler atlanır.
    static func next(in lines: [SavedLine], position: TimeInterval, now: Date, lastShown: (SavedLine) -> Date?) -> SavedLine? {
        lines.filter { line in
            line.time > position - 1
                && !Calendar.current.isDate(line.firstSavedAt, inSameDayAs: now)
                && !(lastShown(line).map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false)
        }
        .min { $0.time < $1.time }
    }

    static func message(savedAt: Date, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.dateTimeStyle = .named
        // Gün sayısı saate göre değil takvime göre: dün gece çizilen "dün"dür.
        let calendar = Calendar.current
        let when = formatter.localizedString(for: calendar.startOfDay(for: savedAt), relativeTo: calendar.startOfDay(for: now))
        return "Bunu \(when) çizmiştin"
    }

    private func show(_ line: SavedLine) {
        let view = EncounterView(lines: line.lines, message: Self.message(savedAt: line.firstSavedAt, now: .now), palette: listening.palette)
        let size = NSHostingController(rootView: view).sizeThatFits(in: NSSize(width: 640, height: 400))
        let panel = NSPanel.overlay(size: size, content: view)
        panel.ignoresMouseEvents = true
        let area = NSScreen.withMouse.visibleFrame
        panel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.minY + 48))
        self.panel?.orderOut(nil)
        self.panel = panel
        panel.fadeIn(0.35)
        Task {
            try? await Task.sleep(for: .seconds(4 + Double(min(line.lines.count, 3))))
            panel.fadeOut(0.5)
        }
    }
}

struct EncounterView: View {
    let lines: [String]
    let message: String
    let palette: ArtworkPalette?
    @State private var isDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(lines.prefix(3).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 21, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .overlay(alignment: .bottom) {
                        PenStroke().trim(from: 0, to: isDrawn || reduceMotion ? 1 : 0)
                            .stroke(Color.pen, style: .init(lineWidth: 2.5, lineCap: .round))
                            .frame(height: 6).offset(y: 5)
                    }
            }
            Text(message).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 20)
        .frame(maxWidth: 640, alignment: .leading)
        .fixedSize()
        .background { PanelBackground(palette: palette, radius: 20) }
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(.easeOut(duration: 0.7).delay(0.35)) { isDrawn = true } }
    }
}
