import SwiftUI
import SwiftData
import MapKit
import Observation
import ZMFCore

enum AppTab: String, CaseIterable, Identifiable {
    case explore, travel, radio, studio, profile
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .explore: return "map.fill"
        case .travel: return "airplane.departure"
        case .radio: return "dot.radiowaves.left.and.right"
        case .studio: return "waveform.and.mic"
        case .profile: return "person.crop.circle"
        }
    }
}

/// Dependency container. Every service is created once here and injected.
@MainActor
@Observable
final class AppModel {
    var tab: AppTab = .explore
    var isLocked = false

    let settings: AppSettings
    let location: LocationService
    let search: SearchService
    let audio: AudioCoordinator
    let voices: VoiceProfileStore
    let renderer: SpeechRenderer
    let navigation: NavigationSession
    let llm: LocalLanguageModel
    let transcriber: LocalTranscriber
    let power: PowerManagementService
    let resources: AIResourceManager
    let voiceLab: VoiceLabModel
    let radio: RadioModel
    let podcasts: PodcastModel
    let music: MusicStudioModel
    let audiobooks: AudiobookModel
    let travel: TravelModel
    let jarvis: JarvisModel
    let productions: ProductionStore
    let library: MusicLibraryStore
    let appleMusic: AppleMusicProvider
    let finalCut: FinalCutEngine
    let container: ModelContainer

    /// Pending action from Siri / Shortcuts.
    var pendingIntent: PendingIntent?

    init() {
        let settings = AppSettings()
        let location = LocationService()
        let audio = AudioCoordinator()
        let voices = VoiceProfileStore()
        let renderer = SpeechRenderer(store: voices)
        let power = PowerManagementService()
        let resources = AIResourceManager(power: power, settings: settings)
        let llm = LocalLanguageModel()
        let navigation = NavigationSession(location: location, audio: audio, renderer: renderer, settings: settings)
        self.settings = settings
        self.location = location
        self.search = SearchService()
        self.audio = audio
        self.voices = voices
        self.renderer = renderer
        self.navigation = navigation
        self.llm = llm
        self.transcriber = LocalTranscriber()
        self.power = power
        self.resources = resources
        self.voiceLab = VoiceLabModel(store: voices, renderer: renderer, resources: resources, settings: settings)
        self.radio = RadioModel(llm: llm, renderer: renderer, audio: audio, resources: resources, settings: settings)
        self.podcasts = PodcastModel(llm: llm, renderer: renderer, audio: audio, resources: resources, settings: settings)
        self.music = MusicStudioModel(audio: audio, llm: llm)
        self.audiobooks = AudiobookModel(renderer: renderer, audio: audio, resources: resources, settings: settings)
        self.travel = TravelModel(settings: settings, location: location)
        self.jarvis = JarvisModel(llm: llm, settings: settings)
        let library = MusicLibraryStore(audio: audio)
        self.library = library
        self.appleMusic = AppleMusicProvider()
        audio.onItemStarted = { [weak library] item in library?.didStart(item) }
        let productions = ProductionStore()
        self.productions = productions
        self.finalCut = FinalCutEngine(store: productions, renderer: renderer, resources: resources, llm: llm, settings: settings)
        self.isLocked = settings.biometricLock
        if let c = try? ModelContainer(for: SavedPlace.self) {
            self.container = c
        } else {
            self.container = try! ModelContainer(for: SavedPlace.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        power.isNavigating = { [weak navigation] in navigation?.isGuiding ?? false }
        // Model releasers: free memory for the job about to run, or everything on a memory warning.
        resources.releasers.append { workload in
            if workload != .voiceCloning && workload != .speechSynthesis { await PocketTTSEngine.shared.unload() }
        }
        resources.releasers.append { [weak llm] workload in
            if workload != .languageModel { llm?.releaseSession() }
        }
    }

    /// True while driving with guidance active: creation tools are disabled.
    var isDrivingLockActive: Bool { navigation.isGuiding && location.isLikelyDriving }

    func savedPlace(kind: String) -> SavedPlace? {
        let k = kind
        var d = FetchDescriptor<SavedPlace>(predicate: #Predicate { $0.kind == k })
        d.fetchLimit = 1
        return try? container.mainContext.fetch(d).first
    }

    func rememberRecent(_ item: MKMapItem) {
        guard settings.keepLocationHistory else { return }
        let c = item.placemark.coordinate
        let place = SavedPlace(name: item.name ?? "Destination", subtitle: item.placemark.title ?? "",
                               latitude: c.latitude, longitude: c.longitude, kind: "recent")
        container.mainContext.insert(place)
        try? container.mainContext.save()
    }

    /// Resolves a spoken/typed destination and opens the route preview. Guidance is
    /// never started automatically; the user confirms with Go.
    @discardableResult
    func planNavigation(to query: String) async -> String {
        tab = .explore
        let lower = query.lowercased()
        var item: MKMapItem?
        if lower == "home" || lower == "work" {
            guard let p = savedPlace(kind: lower) else { return "No \(lower) address saved yet. Search for it in Explore and tap Set as \(lower.capitalized)." }
            item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude)))
            item?.name = p.name
        } else {
            let region = location.location.map { MKCoordinateRegion(center: $0.coordinate, latitudinalMeters: 50_000, longitudinalMeters: 50_000) }
            item = await search.search(query, near: region).first
        }
        guard let item else { return "I couldn't find \(query)." }
        await navigation.planRoutes(to: item)
        return navigation.errorMessage ?? "Route preview ready for \(item.name ?? query). Tap Go to start."
    }

    func deleteAllData() {
        try? container.mainContext.delete(model: SavedPlace.self)
        audio.stop()
        navigation.end()
        for p in voices.profiles { voices.delete(p.id) }
        try? FileManager.default.removeItem(at: AppFiles.root)
        SecureStore.deleteKey()
        settings.resetAll()
        voices.load()
        radio.reload()
        podcasts.reload()
        audiobooks.reload()
        productions.reload()
    }
}

enum PendingIntent: Equatable {
    case navigateHome
    case playStation(String)
    case askJarvis
}
