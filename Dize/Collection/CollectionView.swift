import SwiftData
import SwiftUI

struct CollectionView: View {
    enum Order: String, CaseIterable { case recent = "Son çizilenler", often = "En çok çizilenler" }

    let listening: Listening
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
        Group {
            if lines.isEmpty {
                CollectionEmptyView(status: listening.status)
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(shown) { line in
                            SavedLineRow(line: line) { play(line) }
                                .contextMenu {
                                    Button("Bu Satırdan Çal") { play(line) }
                                    Button(line.note.isEmpty ? "Not Ekle…" : "Notu Düzenle…") { editing = line }
                                    Button("Kopyala") { copy(line) }
                                    Divider()
                                    Button("Sil…", role: .destructive) { deleting = line }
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
        .searchable(text: $search, prompt: "Söz, şarkı, sanatçı")
        .toolbar {
            Picker("Sırala", selection: $order) {
                ForEach(Order.allCases, id: \.self) { Text($0.rawValue) }
            }
        }
        .sheet(item: $editing) { NoteEditor(line: $0) }
        .confirmationDialog("Bu satır koleksiyonundan silinsin mi?", isPresented: .constant(deleting != nil), presenting: deleting) { line in
            Button("Sil", role: .destructive) { context.delete(line); save(); deleting = nil }
            Button("Vazgeç", role: .cancel) { deleting = nil }
        } message: { Text($0.text) }
        .alert("Olmadı", isPresented: .constant(problem != nil), presenting: problem) { _ in
            Button("Tamam") { problem = nil }
        } message: { Text($0) }
    }

    private func play(_ line: SavedLine) {
        Task {
            do {
                try await listening.play(line.trackURI, at: line.time)
            } catch PlayerError.notRunning {
                problem = "Spotify açılamadı."
            } catch PlayerError.notPermitted {
                problem = "Dize'nin Spotify'ı kullanmasına izin yok. Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon bölümünden açabilirsin."
            } catch {
                problem = "Spotify şarkıyı çalmadı. Birazdan tekrar dene."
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
                    if line.count > 1 { Text("\(line.count) kez") }
                    if isHovering {
                        Label(MarkdownExport.timestamp(line.time), systemImage: "play.fill").foregroundStyle(.primary)
                    } else {
                        Text(line.lastSavedAt, format: .dateTime.day().month().year().locale(Locale(identifier: "tr_TR")))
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
        .accessibilityHint("Spotify'da bu satırdan çalar")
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
            TextField("Neden altını çizdin?", text: $note, axis: .vertical).lineLimit(3...6)
            HStack {
                Spacer()
                Button("Vazgeç", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Kaydet") {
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

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Hoşuna giden satırın altını çiz.")
                .font(.system(size: 28, weight: .semibold, design: .serif))
                .overlay(alignment: .bottom) {
                    PenStroke().stroke(Color.pen, style: .init(lineWidth: 3, lineCap: .round)).frame(height: 7).offset(y: 6)
                }
                .padding(.bottom, 6)
            Text("Spotify'da bir şarkı çalarken:").foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow { HStack(spacing: 4) { KeyCap("⌃"); KeyCap("⌥"); KeyCap("L") }; Text("Basılı tut, sözler görünsün. Bırakınca kaybolur.\nKısa basarsan köşede açık kalır.") }
                GridRow { KeyCap("J"); Text("Sözler açıkken bir önceki satıra geç.") }
                GridRow { KeyCap("K"); Text("Seçili satırın altını çiz, tekrar basınca geri al.\nYan yana satırlar tek bölüm olur.") }
            }
            if status == .needsPermission {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Dize'nin Spotify'ı görmesine izin vermen gerekiyor.")
                    Button("Otomasyon Ayarlarını Aç") {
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
