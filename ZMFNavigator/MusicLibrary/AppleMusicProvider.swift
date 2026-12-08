import Foundation
import MusicKit
import Observation

/// Optional Apple Music provider through Apple's official MusicKit APIs.
/// ZMF Music never depends on it: if authorization, a subscription or the MusicKit
/// capability is missing (re-signed builds often lose it), only this provider is disabled.
/// No DRM is bypassed and catalog audio is never passed to any AI engine.
@MainActor
@Observable
final class AppleMusicProvider {
    enum State: Equatable {
        case unknown
        case notAuthorized(String)
        case authorizedNoSubscription
        case ready
        case unavailable(String)
    }

    private(set) var state: State = .unknown
    private(set) var results: [Song] = []
    private(set) var librarySongs: [Song] = []
    private(set) var isSearching = false
    private(set) var lastError: String?

    var statusText: String {
        switch state {
        case .unknown: return "Not checked yet."
        case .notAuthorized(let s): return s
        case .authorizedNoSubscription: return "Apple Music access allowed, but this Apple ID has no subscription that can play the catalog. Your imported and original music still work."
        case .ready: return "Apple Music is available for catalog search and playback."
        case .unavailable(let s): return s
        }
    }

    var canPlayCatalog: Bool { state == .ready }

    /// Reads authorization and subscription status without prompting.
    func refresh() async {
        switch MusicAuthorization.currentStatus {
        case .notDetermined: state = .notAuthorized("Apple Music access has not been requested. It is optional.")
        case .denied: state = .notAuthorized("Apple Music access is off. You can allow it in Settings › Privacy › Media & Apple Music.")
        case .restricted: state = .notAuthorized("Apple Music access is restricted on this device.")
        case .authorized: await checkSubscription()
        @unknown default: state = .unavailable("Unknown Apple Music authorization state.")
        }
    }

    func requestAccess() async {
        let s = await MusicAuthorization.request()
        if s == .authorized { await checkSubscription() } else { await refresh() }
    }

    private func checkSubscription() async {
        do {
            let sub = try await MusicSubscription.current
            state = sub.canPlayCatalogContent ? .ready : .authorizedNoSubscription
        } catch {
            // Typically a missing MusicKit capability after re-signing (developer token unavailable).
            state = .unavailable("Apple Music could not be reached from this build (\(error.localizedDescription)). This usually means the signing service removed the MusicKit capability. Only the Apple Music provider is disabled.")
        }
    }

    func search(_ term: String) async {
        let t = term.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { results = []; return }
        isSearching = true
        defer { isSearching = false }
        do {
            var req = MusicCatalogSearchRequest(term: t, types: [Song.self])
            req.limit = 25
            results = Array(try await req.response().songs)
            lastError = nil
        } catch {
            lastError = "Catalog search failed: \(error.localizedDescription)"
        }
    }

    func loadLibrary() async {
        do {
            var req = MusicLibraryRequest<Song>()
            req.limit = 100
            librarySongs = Array(try await req.response().items)
            lastError = nil
        } catch {
            lastError = "Your Apple Music library could not be read: \(error.localizedDescription)"
        }
    }

    /// Plays through Apple's own player. ZMF's audio engine never touches this audio.
    func play(_ songs: [Song], startAt song: Song? = nil) async {
        guard !songs.isEmpty else { return }
        do {
            let player = ApplicationMusicPlayer.shared
            player.queue = ApplicationMusicPlayer.Queue(for: songs, startingAt: song)
            try await player.play()
            lastError = nil
        } catch {
            lastError = "Playback failed: \(error.localizedDescription)"
        }
    }

    func pause() { ApplicationMusicPlayer.shared.pause() }
}
