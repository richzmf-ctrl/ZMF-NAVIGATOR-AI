import SwiftUI
import ZMFCore

struct AudiobookLibraryView: View {
    @Environment(AppModel.self) private var app
    @State private var importing = false
    @State private var pasting = false
    @State private var pastedTitle = ""
    @State private var pastedText = ""

    var body: some View {
        let m = app.audiobooks
        List {
            Section {
                Button { importing = true } label: { Label("Import TXT, Markdown, EPUB or PDF", systemImage: "square.and.arrow.down") }
                Button { pasting = true } label: { Label("Write or paste a story", systemImage: "square.and.pencil") }
                if let e = m.error { Text(e).font(.caption).foregroundStyle(ZMFTheme.warning) }
            } footer: {
                Text("Only import books you have the right to use. DRM-protected EPUBs and scanned PDFs without text aren't supported.")
            }
            Section("Library") {
                if m.books.isEmpty { Text("No books yet.").foregroundStyle(.secondary) }
                ForEach(m.books) { b in
                    NavigationLink(value: b.id) {
                        VStack(alignment: .leading) {
                            Text(b.title).font(.headline)
                            Text("\(b.chapters.count) chapters · \(b.rendered.count) rendered").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { m.delete(b) } }
                }
            }
        }
        .navigationTitle("Audiobook Studio")
        .navigationDestination(for: UUID.self) { id in AudiobookDetailView(bookID: id) }
        .zmfScreen()
        .fileImporter(isPresented: $importing, allowedContentTypes: BookImporter.types) { result in
            if case .success(let url) = result { m.importFile(url) }
        }
        .sheet(isPresented: $pasting) {
            NavigationStack {
                Form {
                    TextField("Title", text: $pastedTitle)
                    TextEditor(text: $pastedText).frame(minHeight: 300)
                }
                .navigationTitle("New story")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") { m.addBook(title: pastedTitle.isEmpty ? "My story" : pastedTitle, text: pastedText); pasting = false; pastedText = "" }
                            .disabled(pastedText.isEmpty)
                    }
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { pasting = false } }
                }
            }
        }
    }
}

struct AudiobookDetailView: View {
    @Environment(AppModel.self) private var app
    let bookID: UUID
    @State private var sleepMinutes = 0

    var body: some View {
        let m = app.audiobooks
        if let book = m.book(bookID) {
            Form {
                Section("Production") {
                    Picker("Mode", selection: Binding(get: { book.mode }, set: { var b = book; b.mode = $0; m.update(b) })) {
                        ForEach(AudiobookMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    voicePicker("Narrator", current: book.narratorVoice) { v in var b = book; b.narratorVoice = v; m.update(b) }
                }
                if book.mode != .singleNarrator {
                    Section("Character voices") {
                        let names = m.allCharacters(in: book)
                        if names.isEmpty { Text("No attributed dialogue found.").foregroundStyle(.secondary) }
                        ForEach(names, id: \.self) { name in
                            voicePicker(name, current: book.characterVoices[name] ?? book.narratorVoice) { v in
                                var b = book; b.characterVoices[name] = v; m.update(b)
                            }
                        }
                    }
                }
                Section {
                    if m.isRendering {
                        ProgressView(value: m.progress) { Text(m.status).font(.caption) }
                        Button("Pause rendering") { m.cancel() }
                    } else if !m.status.isEmpty {
                        Text(m.status).font(.caption)
                    }
                    ForEach(book.chapters) { ch in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(ch.title).font(.subheadline.weight(.semibold))
                                Text("\(ch.wordCount) words").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if book.rendered[ch.index] != nil {
                                Button { m.play(bookID: book.id, chapter: ch.index) } label: { Image(systemName: "play.circle.fill").font(.title2) }
                                    .buttonStyle(.borderless)
                                Button { m.render(bookID: book.id, chapter: ch.index, thenPlay: false) } label: { Image(systemName: "arrow.clockwise") }
                                    .buttonStyle(.borderless).accessibilityLabel("Regenerate chapter")
                            } else {
                                Button("Render") { m.render(bookID: book.id, chapter: ch.index) }.buttonStyle(.borderless).disabled(m.isRendering)
                            }
                        }
                    }
                } header: { Text("Chapters") }
                listeningSection(book)
                Section {
                    ForEach(Array(book.rendered.keys.sorted()), id: \.self) { i in
                        if let f = book.rendered[i] {
                            ShareLink("Export \(book.chapters[i].title) (WAV)", item: m.folder(book).appendingPathComponent(f))
                        }
                    }
                    Button("Delete rendered audio", role: .destructive) { m.deleteRenders(bookID: book.id) }
                } header: { Text("Export") } footer: {
                    Text("Exports are WAV. M4B with chapter metadata isn't implemented in v0.1.")
                }
            }
            .navigationTitle(book.title)
            .zmfScreen()
        } else {
            Text("Book not found")
        }
    }

    private static let speeds: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]
    private static let sleepChoices: [Int] = [5, 15, 30, 45, 60]

    private func setSleep(_ minutes: Int) {
        app.audio.sleepTimerEnd = minutes == 0 ? nil : Date().addingTimeInterval(Double(minutes * 60))
    }

    private func bookmarkTitle(_ bm: Bookmark, in book: Audiobook) -> String {
        let index = min(bm.chapter, book.chapters.count - 1)
        let percent = Int(bm.fraction * 100)
        return bm.note + ": " + book.chapters[index].title + " at " + String(percent) + "%"
    }

    private func openBookmark(_ bm: Bookmark, in book: Audiobook) {
        app.audiobooks.play(bookID: book.id, chapter: bm.chapter)
        let audio = app.audio
        let fraction = bm.fraction
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            audio.seek(to: fraction)
        }
    }

    @ViewBuilder
    private func listeningSection(_ book: Audiobook) -> some View {
        Section("Listening") {
            Picker("Speed", selection: Bindable(app.audio).playbackRate) {
                ForEach(Self.speeds, id: \.self) { rate in
                    Text(String(format: "%.2gx", Double(rate))).tag(rate)
                }
            }
            Picker("Sleep timer", selection: $sleepMinutes) {
                Text("Off").tag(0)
                ForEach(Self.sleepChoices, id: \.self) { minutes in
                    Text(String(minutes) + " min").tag(minutes)
                }
            }
            .onChange(of: sleepMinutes) { _, v in setSleep(v) }
            Button("Add bookmark") {
                app.audiobooks.addBookmark(bookID: book.id, note: "Bookmark " + String(book.bookmarks.count + 1))
            }
            ForEach(book.bookmarks) { bm in
                Button(bookmarkTitle(bm, in: book)) { openBookmark(bm, in: book) }
            }
        }
    }

    private func voicePicker(_ title: String, current: String, set: @escaping (String) -> Void) -> some View {
        Picker(title, selection: Binding(get: { current }, set: set)) {
            ForEach(app.renderer.availableVoices(for: .audiobook)) { v in Text(v.name).tag(v.id) }
        }
    }
}
