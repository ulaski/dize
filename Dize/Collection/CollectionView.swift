// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftData
import SwiftUI

struct CollectionView: View {
    enum Order: CaseIterable {
        case recent, often
        var title: LocalizedStringKey { self == .recent ? "Recently Underlined" : "Most Underlined" }
    }

    let listening: Listening
    let shortcut: () -> Shortcut
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedLine.lastSavedAt, order: .reverse) private var lines: [SavedLine]
    @State private var search = ""
    @State private var order = Order.recent
    @State private var editing: SavedLine?
    @State private var deleting: SavedLine?
    @State private var problem: String?

    private var shown: [SavedLine] {
        let found = search.isEmpty ? lines : lines.filter { line in
            [line.text, line.title, line.artist, line.note].contains { $0.localizedStandardContains(search) }
        }
        return order == .recent ? found : found.sorted { ($0.count, $0.lastSavedAt) > ($1.count, $1.lastSavedAt) }
    }

    var body: some View {
        let shown = self.shown  // Searching a big collection takes a moment, so do it once.
        Group {
            if lines.isEmpty {
                CollectionEmptyView(status: listening.status, shortcut: shortcut())
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(shown) { line in
                            SavedLineRow(line: line) { play(line) }
                                .contextMenu {
                                    Button("Play from This Line") { play(line) }
                                    Button(line.note.isEmpty ? "Add Note…" : "Edit Note…") { editing = line }
                                    Button("Copy") { copy(line) }
                                    Divider()
                                    Button("Delete…", role: .destructive) { deleting = line }
                                }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(minWidth: 520, minHeight: 420)
        .navigationTitle("Dize")
        .searchable(text: $search, prompt: "Lyrics, song, artist")
        .toolbar {
            Picker("Sort By", selection: $order) {
                ForEach(Order.allCases, id: \.self) { Text($0.title) }
            }
        }
        .sheet(item: $editing) { NoteEditor(line: $0) }
        .confirmationDialog("Delete this from your collection?", isPresented: .constant(deleting != nil), presenting: deleting) { line in
            Button("Delete", role: .destructive) { context.delete(line); save(); deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text($0.text) }
        .alert("That Didn’t Work", isPresented: .constant(problem != nil), presenting: problem) { _ in
            Button("OK") { problem = nil }
        } message: { Text($0) }
    }

    private func play(_ line: SavedLine) {
        Task {
            do {
                try await listening.play(line.trackURI, at: line.time)
            } catch PlayerError.notRunning {
                problem = String(localized: "Spotify couldn’t be opened.")
            } catch PlayerError.notPermitted {
                problem = String(localized: "Dize doesn’t have permission to use Spotify. You can allow it in System Settings › Privacy & Security › Automation.")
            } catch {
                problem = String(localized: "Spotify didn’t play the song. Try again in a moment.")
            }
        }
    }

    private func copy(_ line: SavedLine) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(line.text)\n\(line.title), \(line.artist)", forType: .string)
    }

    private func save() {
        do { try context.save() } catch { problem = error.localizedDescription }
    }
}

struct SavedLineRow: View {
    let line: SavedLine
    let play: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: 13) {
                ForEach(Array(line.lines.enumerated()), id: \.offset) { _, text in
                    Text(text)
                        .font(.system(size: 23, weight: .semibold, design: .serif))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .overlay(alignment: .bottom) {
                            PenStroke().stroke(Color.pen, style: .init(lineWidth: 2.5, lineCap: .round))
                                .frame(height: 6).offset(y: 5)
                        }
                }
                if !line.note.isEmpty {
                    Text(line.note).font(.system(size: 14)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 8) {
                    Artwork(url: line.artworkURL, size: 22)
                    Text("\(Text(line.title).foregroundStyle(.primary)) \(line.artist)").lineLimit(1)
                    Spacer(minLength: 12)
                    if line.count > 1 { Text("\(line.count) times") }
                    if isHovering {
                        Label(MarkdownExport.timestamp(line.time), systemImage: "play.fill").foregroundStyle(.primary)
                    } else {
                        Text(line.lastSavedAt, format: .dateTime.day().month().year())
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(height: 22)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(isHovering ? 0.06 : 0), in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityHint("Plays from this line in Spotify")
    }
}

private struct NoteEditor: View {
    let line: SavedLine
    @State private var note = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(line.text).font(.system(size: 18, weight: .semibold, design: .serif))
            TextField("Why did you underline this?", text: $note, axis: .vertical).lineLimit(3...6)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    line.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    try? context.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { note = line.note }
    }
}

struct CollectionEmptyView: View {
    let status: Listening.Status
    let shortcut: Shortcut

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Underline the lines you love.")
                .font(.system(size: 28, weight: .semibold, design: .serif))
                .overlay(alignment: .bottom) {
                    PenStroke().stroke(Color.pen, style: .init(lineWidth: 3, lineCap: .round)).frame(height: 7).offset(y: 6)
                }
                .padding(.bottom, 6)
            Text("While a song is playing in Spotify:").foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow { HStack(spacing: 4) { ForEach(shortcut.caps, id: \.self) { KeyCap($0) } }; Text("Hold to see the lyrics, let go to hide them.\nTap to keep them on screen, then drag them anywhere, even onto the notch.") }
                GridRow { KeyCap(Shortcut.name(of: Shortcut.previousLine)); Text("Go back a line while the lyrics are open.") }
                GridRow { KeyCap(Shortcut.name(of: Shortcut.underline)); Text("Underline the selected line, press again to undo.\nLines next to each other become one passage.") }
            }
            if status == .needsPermission {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Dize needs your permission to see what’s playing in Spotify.")
                    Button("Open Automation Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }
                }
                .padding(.top, 8)
            }
        }
        .font(.system(size: 14))
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
