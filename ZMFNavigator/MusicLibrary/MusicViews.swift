import SwiftUI
import PhotosUI
import MusicKit
import UniformTypeIdentifiers
import ZMFCore

/// ZMF Music: on-demand library of imported and original music. No radio stations.
struct MusicHomeView: View {
    @Environment(AppModel.self) private var app
    @State private var importing = false
    @State private var newPlaylist = false
    @State private var playlistName = ""

    private var lib: MusicLibraryStore { app.library }
    static let audioTypes: [UTType] = {
        var t: [UTType] = [.audio, .mp3, .wav, .mpeg4Audio, .aiff]
        if let flac = UTType(filenameExtension: "flac") { t.append(flac) }
        return t
    }()

    var body: some View {
        List {
            if let m = lib.message {
                Section { NoticeBanner(symbol: "info.circle", text: m, color: ZMFTheme.electric).onTapGesture { lib.message = nil } }
            }
            Section {
                NavigationLink { NowPlayingView() } label: { Label("Now Playing & Queue", systemImage: "play.square.stack") }
                Button { importing = true } label: { Label(lib.isImporting ? "Importing…" : "Import music files", systemImage: "square.and.arrow.down") }
                    .disabled(lib.isImporting)
                Text("MP3, WAV, AAC/M4A, AIFF and FLAC (when iOS can decode the file). Files are copied into ZMF Music and play offline.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Section("Library") {
                NavigationLink { TrackListView(title: "Songs", source: .all) } label: { row("Songs", "music.note", lib.index.tracks.count) }
                NavigationLink { AlbumListView() } label: { row("Albums", "square.stack", lib.index.albums.count) }
                NavigationLink { ArtistListView() } label: { row("Artists", "music.mic", lib.index.artists.count) }
                NavigationLink { TrackListView(title: "Favorites", source: .favorites) } label: { row("Favorites", "heart.fill", lib.index.favorites.count) }
                NavigationLink { TrackListView(title: "Recently Played", source: .recent) } label: { row("Recently Played", "clock", lib.index.recentlyPlayed.count) }
                NavigationLink { TrackListView(title: "Recently Added", source: .added) } label: { row("Recently Added", "sparkles", min(lib.index.tracks.count, 50)) }
            }
            Section("Playlists") {
                ForEach(lib.index.playlists) { p in
                    NavigationLink { PlaylistView(id: p.id) } label: { row(p.name, p.symbol, p.trackIDs.count) }
                }
                .onDelete { idx in for i in idx { lib.deletePlaylist(lib.index.playlists[i].id) } }
                Button { playlistName = ""; newPlaylist = true } label: { Label("New playlist", systemImage: "plus") }
            }
            Section("ZMF Original Collections") {
                ForEach(MusicCollections.all) { c in
                    NavigationLink { CollectionView(collection: c) } label: {
                        HStack {
                            Image(systemName: c.symbol).frame(width: 30).foregroundStyle(ZMFTheme.electric)
                            VStack(alignment: .leading) {
                                Text("\(c.code) · \(c.title)").font(.subheadline)
                                Text(c.summary).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(lib.index.tracks(inCollection: c.code).count)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Create") {
                NavigationLink { MusicStudioView() } label: { Label("Music Studio (compose, MIDI, lyrics)", systemImage: "pianokeys") }
            }
            Section("Optional") {
                NavigationLink { AppleMusicView() } label: { Label("Apple Music", systemImage: "applelogo") }
            }
        }
        .navigationTitle("ZMF Music")
        .zmfScreen()
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.audioTypes,
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await lib.importFiles(urls) } }
        }
        .alert("New playlist", isPresented: $newPlaylist) {
            TextField("Name", text: $playlistName)
            Button("Create") { _ = lib.createPlaylist(playlistName) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func row(_ title: String, _ symbol: String, _ count: Int) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text("\(count)").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ArtworkThumb: View {
    @Environment(AppModel.self) private var app
    let file: String?
    var size: CGFloat = 44
    var body: some View {
        Group {
            if let img = app.library.artworkImage(file) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(ZMFTheme.electric)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(ZMFTheme.electric.opacity(0.15))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18))
    }
}

struct TrackRow: View {
    @Environment(AppModel.self) private var app
    let track: LibraryTrack
    var body: some View {
        HStack(spacing: 12) {
            ArtworkThumb(file: track.artworkFile)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(track.title).font(.subheadline.weight(app.audio.current?.trackID == track.id ? .bold : .regular)).lineLimit(1)
                    if track.source == .original { StatusPill(text: "Original") }
                }
                Text("\(track.artist) · \(track.album)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if track.isFavorite { Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink) }
            Text(ProductionDetailView.time(track.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

/// Shared context menu for a track.
struct TrackMenu: ViewModifier {
    @Environment(AppModel.self) private var app
    let track: LibraryTrack
    @State private var editing = false
    @State private var confirmDelete = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button { app.library.playNext(track) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
                Button { app.library.addToQueue(track) } label: { Label("Add to queue", systemImage: "text.append") }
                Button { app.library.toggleFavorite(track.id) } label: {
                    Label(track.isFavorite ? "Remove favorite" : "Favorite", systemImage: track.isFavorite ? "heart.slash" : "heart")
                }
                Menu("Add to playlist") {
                    ForEach(app.library.index.playlists) { p in Button(p.name) { app.library.add([track.id], to: p.id) } }
                    Button("New playlist") { _ = app.library.createPlaylist(track.title, tracks: [track.id]) }
                }
                Button { editing = true } label: { Label("Edit info & artwork", systemImage: "pencil") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete from library", systemImage: "trash") }
            }
            .sheet(isPresented: $editing) { TrackEditor(track: track) }
            .confirmationDialog("Delete “\(track.title)” and its file?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { app.library.delete(track.id) }
            }
    }
}

extension View {
    func trackMenu(_ t: LibraryTrack) -> some View { modifier(TrackMenu(track: t)) }
}

struct TrackListView: View {
    enum Source { case all, favorites, recent, added }
    @Environment(AppModel.self) private var app
    let title: String
    let source: Source
    @State private var query = ""

    private var tracks: [LibraryTrack] {
        let idx = app.library.index
        switch source {
        case .all: return idx.search(query).sorted { $0.title.lowercased() < $1.title.lowercased() }
        case .favorites: return idx.favorites
        case .recent: return idx.recentlyPlayed
        case .added: return idx.recentlyAdded
        }
    }

    var body: some View {
        let list = tracks
        List {
            if list.isEmpty {
                EmptyStateView(symbol: "music.note", title: "Nothing here yet", message: "Import music files or compose an original collection.")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    HStack {
                        Button { app.library.play(list) } label: { Label("Play", systemImage: "play.fill") }
                        Spacer()
                        Button { app.library.play(list, shuffled: true) } label: { Label("Shuffle", systemImage: "shuffle") }
                    }
                    .buttonStyle(.bordered)
                }
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                Button { app.library.play(list, startAt: i) } label: { TrackRow(track: t) }
                    .foregroundStyle(.primary)
                    .trackMenu(t)
            }
        }
        .searchable(text: $query, prompt: "Search songs, artists, albums")
        .navigationTitle(title)
        .zmfScreen()
    }
}

struct AlbumListView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        List(app.library.index.albums) { a in
            NavigationLink { AlbumView(album: a) } label: {
                HStack {
                    ArtworkThumb(file: a.artworkFile, size: 54)
                    VStack(alignment: .leading) {
                        Text(a.title).font(.subheadline.weight(.semibold))
                        Text("\(a.artist) · \(a.tracks.count) songs").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Albums")
        .zmfScreen()
    }
}

struct AlbumView: View {
    @Environment(AppModel.self) private var app
    let album: AlbumGroup
    @State private var photo: PhotosPickerItem?

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    ArtworkThumb(file: album.artworkFile, size: 180)
                    Text(album.title).font(.title3.bold())
                    Text(album.artist).foregroundStyle(.secondary)
                    Text("\(album.tracks.count) songs · \(ProductionDetailView.time(album.duration))").font(.caption).foregroundStyle(.secondary)
                    PhotosPicker(selection: $photo, matching: .images) { Label("Album artwork", systemImage: "photo") }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                HStack {
                    Button { app.library.play(album.tracks) } label: { Label("Play", systemImage: "play.fill") }
                    Spacer()
                    Button { app.library.play(album.tracks, shuffled: true) } label: { Label("Shuffle", systemImage: "shuffle") }
                }
                .buttonStyle(.bordered)
            }
            ForEach(Array(album.tracks.enumerated()), id: \.element.id) { i, t in
                Button { app.library.play(album.tracks, startAt: i) } label: { TrackRow(track: t) }
                    .foregroundStyle(.primary)
                    .trackMenu(t)
            }
        }
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .zmfScreen()
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    app.library.setArtwork(data, for: album.tracks.map(\.id))
                }
            }
        }
    }
}

struct ArtistListView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        List(app.library.index.artists) { a in
            NavigationLink {
                List {
                    Section {
                        Text("\(a.albums.count) albums · \(a.trackCount) songs").font(.caption).foregroundStyle(.secondary)
                        Button { app.library.play(a.albums.flatMap(\.tracks), shuffled: true) } label: { Label("Shuffle artist", systemImage: "shuffle") }
                    }
                    ForEach(a.albums) { al in NavigationLink(al.title) { AlbumView(album: al) } }
                }
                .navigationTitle(a.name)
                .zmfScreen()
            } label: {
                HStack {
                    Image(systemName: "music.mic").frame(width: 44, height: 44).background(ZMFTheme.electric.opacity(0.15), in: Circle())
                    Text(a.name)
                    Spacer()
                    Text("\(a.trackCount)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Artists")
        .zmfScreen()
    }
}

struct PlaylistView: View {
    @Environment(AppModel.self) private var app
    let id: UUID
    @State private var renaming = false
    @State private var name = ""
    @State private var adding = false

    private var playlist: Playlist? { app.library.index.playlists.first { $0.id == id } }

    var body: some View {
        let tracks = playlist.map { app.library.index.tracks(in: $0) } ?? []
        List {
            Section {
                HStack {
                    Button { app.library.play(tracks) } label: { Label("Play", systemImage: "play.fill") }.disabled(tracks.isEmpty)
                    Spacer()
                    Button { app.library.play(tracks, shuffled: true) } label: { Label("Shuffle", systemImage: "shuffle") }.disabled(tracks.isEmpty)
                }
                .buttonStyle(.bordered)
                Button { adding = true } label: { Label("Add songs", systemImage: "plus") }
            }
            ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in
                Button { app.library.play(tracks, startAt: i) } label: { TrackRow(track: t) }.foregroundStyle(.primary)
            }
            .onDelete { app.library.removeFromPlaylist(id, at: $0) }
            .onMove { app.library.movePlaylist(id, from: $0, to: $1) }
        }
        .navigationTitle(playlist?.name ?? "Playlist")
        .toolbar {
            ToolbarItem { EditButton() }
            ToolbarItem { Button("Rename") { name = playlist?.name ?? ""; renaming = true } }
        }
        .alert("Rename playlist", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Save") { app.library.renamePlaylist(id, name) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                List(app.library.index.tracks.sorted { $0.title < $1.title }) { t in
                    Button { app.library.add([t.id], to: id) } label: {
                        HStack {
                            TrackRow(track: t)
                            if playlist?.trackIDs.contains(t.id) == true { Image(systemName: "checkmark").foregroundStyle(ZMFTheme.success) }
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .navigationTitle("Add songs")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { adding = false } } }
            }
        }
        .zmfScreen()
    }
}

struct TrackEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var track: LibraryTrack
    @State private var photo: PhotosPickerItem?
    @State private var trackNumber = ""
    @State private var year = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        ArtworkThumb(file: track.artworkFile, size: 80)
                        PhotosPicker(selection: $photo, matching: .images) { Text("Choose artwork") }
                        if track.artworkFile != nil { Button("Remove") { track.artworkFile = nil }.foregroundStyle(ZMFTheme.danger) }
                    }
                }
                Section("Info") {
                    TextField("Title", text: $track.title)
                    TextField("Artist", text: $track.artist)
                    TextField("Album", text: $track.album)
                    TextField("Genre", text: $track.genre)
                    TextField("Track number", text: $trackNumber).keyboardType(.numberPad)
                    TextField("Year", text: $year).keyboardType(.numberPad)
                }
                Section {
                    LabeledContent("File", value: track.fileName)
                    LabeledContent("Source", value: track.source == .original ? "Original (made on this iPhone)" : "Imported")
                    LabeledContent("Plays", value: "\(track.playCount)")
                }
            }
            .navigationTitle("Edit info")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        track.trackNumber = Int(trackNumber)
                        track.year = Int(year)
                        app.library.update(track)
                        dismiss()
                    }
                }
            }
            .onAppear {
                trackNumber = track.trackNumber.map(String.init) ?? ""
                year = track.year.map(String.init) ?? ""
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let name = app.library.saveArtwork(data) {
                        track.artworkFile = name
                    }
                }
            }
        }
    }
}

struct CollectionView: View {
    @Environment(AppModel.self) private var app
    let collection: MusicCollection
    @State private var count = 3

    var body: some View {
        let tracks = app.library.index.tracks(inCollection: collection.code)
        List {
            Section {
                Text(collection.summary)
                if let n = collection.note { Text(n).font(.caption).foregroundStyle(.secondary) }
                Text("Styles: " + collection.presets.map(\.displayName).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
            }
            Section("Compose on this iPhone") {
                Stepper("New tracks: \(count)", value: $count, in: 1...6)
                if let s = app.library.renderStatus {
                    HStack { ProgressView(); Text(s).font(.footnote) }
                    Button("Stop", role: .destructive) { app.library.cancelRender() }
                } else {
                    Button("Compose \(count) track\(count == 1 ? "" : "s")") {
                        app.library.renderCollection(collection, count: count, resources: app.resources)
                    }
                    .disabled(app.isDrivingLockActive)
                }
                Text("About 2 minutes each, rendered one at a time and saved as AAC with a MIDI file.").font(.caption2).foregroundStyle(.secondary)
            }
            if !tracks.isEmpty {
                Section("Tracks") {
                    HStack {
                        Button { app.library.play(tracks) } label: { Label("Play", systemImage: "play.fill") }
                        Spacer()
                        Button { app.library.play(tracks, shuffled: true) } label: { Label("Shuffle", systemImage: "shuffle") }
                    }
                    .buttonStyle(.bordered)
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                        Button { app.library.play(tracks, startAt: i) } label: { TrackRow(track: t) }
                            .foregroundStyle(.primary)
                            .trackMenu(t)
                    }
                }
            }
        }
        .navigationTitle("\(collection.code) · \(collection.title)")
        .navigationBarTitleDisplayMode(.inline)
        .zmfScreen()
    }
}

/// Full player with queue, shuffle, repeat, crossfade and sleep timer.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var app
    @State private var sleepMinutes = 30

    var body: some View {
        @Bindable var audio = app.audio
        List {
            Section {
                VStack(spacing: 12) {
                    if let f = audio.current?.artworkFile, let img = UIImage(contentsOfFile: f.path) {
                        Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 260).clipShape(RoundedRectangle(cornerRadius: 18))
                    } else {
                        Image(systemName: audio.current?.artworkSymbol ?? "music.note").font(.system(size: 80)).foregroundStyle(ZMFTheme.electric)
                            .frame(width: 220, height: 220).background(ZMFTheme.electric.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
                    }
                    Text(audio.current?.title ?? "Nothing playing").font(.title3.bold()).multilineTextAlignment(.center)
                    Text(audio.current?.subtitle ?? "").font(.subheadline).foregroundStyle(.secondary)
                    Slider(value: Binding(get: { audio.progress }, set: { audio.seek(to: $0) }))
                    HStack {
                        Text(ProductionDetailView.time(audio.progress * audio.duration))
                        Spacer()
                        Text(ProductionDetailView.time(audio.duration))
                    }
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    HStack(spacing: 34) {
                        Button { audio.shuffle.toggle() } label: { Image(systemName: "shuffle").foregroundStyle(audio.shuffle ? ZMFTheme.electric : .secondary) }
                            .accessibilityLabel(audio.shuffle ? "Shuffle on" : "Shuffle off")
                        Button { audio.previous() } label: { Image(systemName: "backward.fill") }.accessibilityLabel("Previous")
                        Button { audio.togglePlayPause() } label: { Image(systemName: audio.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 52)) }
                            .accessibilityLabel(audio.isPlaying ? "Pause" : "Play")
                        Button { audio.skip() } label: { Image(systemName: "forward.fill") }.accessibilityLabel("Next")
                        Button { audio.repeatMode = next(audio.repeatMode) } label: {
                            Image(systemName: audio.repeatMode.symbol).foregroundStyle(audio.repeatMode == .off ? .secondary : ZMFTheme.electric)
                        }
                        .accessibilityLabel("Repeat \(audio.repeatMode.rawValue)")
                    }
                    .font(.title2).buttonStyle(.borderless)
                    if audio.current?.isAIGenerated == true { StatusPill(text: "AI-generated / original") }
                }
                .frame(maxWidth: .infinity)
            }
            Section("Playback") {
                Stepper(audio.crossfadeSeconds == 0 ? "Crossfade: off" : "Crossfade: \(Int(audio.crossfadeSeconds)) s",
                        value: $audio.crossfadeSeconds, in: 0...12, step: 1)
                Text("Crossfade applies between music tracks only.").font(.caption2).foregroundStyle(.secondary)
                if let end = audio.sleepTimerEnd {
                    HStack {
                        Text("Sleep timer: stops at \(end.formatted(date: .omitted, time: .shortened))")
                        Spacer()
                        Button("Cancel") { audio.sleepTimerEnd = nil }
                    }
                } else {
                    Stepper("Sleep timer: \(sleepMinutes) min", value: $sleepMinutes, in: 5...240, step: 5)
                    Button("Start sleep timer") { audio.sleepTimerEnd = Date().addingTimeInterval(Double(sleepMinutes) * 60) }
                }
            }
            Section("Up next (\(audio.queue.count))") {
                ForEach(audio.queue) { item in
                    VStack(alignment: .leading) {
                        Text(item.title).font(.subheadline)
                        Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { audio.removeFromQueue(at: $0) }
                .onMove { audio.moveInQueue(from: $0, to: $1) }
                if !audio.queue.isEmpty { Button("Clear queue", role: .destructive) { audio.clearQueue() } }
            }
        }
        .toolbar { EditButton() }
        .navigationTitle("Now Playing")
        .zmfScreen()
    }

    private func next(_ m: RepeatMode) -> RepeatMode {
        switch m {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

struct AppleMusicView: View {
    @Environment(AppModel.self) private var app
    @State private var term = ""
    private var am: AppleMusicProvider { app.appleMusic }

    var body: some View {
        List {
            Section {
                Text(am.statusText).font(.footnote)
                Text("Apple Music is optional and plays through Apple’s own player. ZMF never copies, records or feeds Apple Music audio into its AI engines.")
                    .font(.caption2).foregroundStyle(.secondary)
                switch am.state {
                case .unknown, .notAuthorized:
                    Button("Allow Apple Music access") { Task { await am.requestAccess() } }
                default:
                    Button("Check again") { Task { await am.refresh() } }
                }
            }
            if am.canPlayCatalog {
                Section("Search the Apple Music catalog") {
                    HStack {
                        TextField("Songs or artists", text: $term).onSubmit { Task { await am.search(term) } }
                        if am.isSearching { ProgressView() }
                    }
                    ForEach(am.results, id: \.id) { song in songRow(song, in: am.results) }
                }
            }
            if am.state == .ready || am.state == .authorizedNoSubscription {
                Section("Your Apple Music library") {
                    Button("Load library songs") { Task { await am.loadLibrary() } }
                    ForEach(am.librarySongs, id: \.id) { song in songRow(song, in: am.librarySongs) }
                }
            }
            if let e = am.lastError { Section { NoticeBanner(symbol: "exclamationmark.triangle", text: e) } }
        }
        .navigationTitle("Apple Music")
        .zmfScreen()
        .task { await am.refresh() }
    }

    private func songRow(_ song: Song, in list: [Song]) -> some View {
        Button { Task { await am.play(list, startAt: song) } } label: {
            VStack(alignment: .leading) {
                Text(song.title).font(.subheadline)
                Text(song.artistName).font(.caption).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}
