import Foundation
import Observation

/// Sözler açıkken ekranda ne göründüğü: hangi satırlar, hangisi seçili, hangileri çizili.
@Observable
final class PeekModel {
    let listening: Listening
    /// Sözler köşede açık duruyor.
    var isPinned = false

    private(set) var currentIndex: Int?
    private(set) var savedKeys: Set<String> = []
    private(set) var feedback: String?
    private var targetIndex: Int?
    private var chosenIndex: Int?

    @ObservationIgnored private let store: LineStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var underlines: Underlines?
    @ObservationIgnored private var lastAction = Date.distantPast

    /// J ile seçilen satır bu kadar süre sonra bırakılır ve seçim yeniden şarkıyı izler.
    static let selectionLifetime: TimeInterval = 4

    init(listening: Listening, store: LineStore, now: @escaping () -> Date = { .now }) {
        self.listening = listening
        self.store = store
        self.now = now
    }

    /// J ile seçilen satır, seçilmediyse az önce geçen satır.
    var selectedIndex: Int? { chosenIndex ?? targetIndex }

    var selectedIsSaved: Bool {
        guard let index = selectedIndex, let lines = listening.lyrics?.lines, lines.indices.contains(index) else { return false }
        return isSaved(lines[index])
    }

    /// Şimdiki satırın çevresi; seçim yukarı kaydıkça pencere de onunla kayar.
    func visibleRange(count: Int, before: Int) -> Range<Int> {
        guard let total = listening.lyrics?.lines.count else { return 0..<0 }
        let current = currentIndex ?? 0
        let start = max(0, min(current - before, (selectedIndex ?? current) - (before > 1 ? 1 : 0)))
        return start..<min(total, start + count)
    }

    func begin() {
        chosenIndex = nil
        feedback = nil
        underlines?.reload()
        savedKeys = underlines?.savedKeys ?? []
        tick()
    }

    func tick() {
        if underlines?.track.uri != listening.track?.uri {
            underlines = listening.track.map { Underlines(store: store, track: $0) }
            savedKeys = underlines?.savedKeys ?? []
            chosenIndex = nil
            feedback = nil
        }
        if now().timeIntervalSince(lastAction) > Self.selectionLifetime {
            if chosenIndex != nil { chosenIndex = nil }
            if feedback != nil { feedback = nil }
        }
        let position = listening.position
        let current = listening.lyrics?.index(at: position)
        let target = listening.lyrics?.targetIndex(at: position)
        if current != currentIndex { currentIndex = current }
        if target != targetIndex { targetIndex = target }
    }

    func selectPrevious() {
        guard let lyrics = listening.lyrics, let selected = selectedIndex,
              let previous = lyrics.filledIndex(before: selected) else { return }
        choose(previous)
        feedback = nil
    }

    func toggleSelected() {
        guard let lyrics = listening.lyrics, let underlines, let index = selectedIndex else { return }
        // Seçim burada kalsın ki ardından J tam bir üst satıra gitsin.
        choose(index)
        do {
            feedback = switch try underlines.toggle(index, in: lyrics, date: now()) {
            case .underlined(lines: 1): String(localized: "Underlined")
            case .underlined(let lines): String(localized: "\(lines) lines underlined")
            case .repeated(let count): String(localized: "Underlined \(count) times")
            case .undone: String(localized: "Undone")
            }
        } catch {
            feedback = String(localized: "Couldn’t save: \(error.localizedDescription)")
        }
        savedKeys = underlines.savedKeys
    }

    func isSaved(_ line: LyricLine) -> Bool {
        !line.isBlank && savedKeys.contains(LineStore.key(line.text))
    }

    private func choose(_ index: Int) {
        chosenIndex = index
        lastAction = now()
    }
}
