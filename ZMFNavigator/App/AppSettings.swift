import Foundation
import Observation
import ZMFCore

/// User preferences, persisted to UserDefaults.
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults = UserDefaults.standard

    var units: DistanceUnits { didSet { defaults.set(units.rawValue, forKey: "units") } }
    var announcementStyle: AnnouncementStyle { didSet { defaults.set(announcementStyle.rawValue, forKey: "announcementStyle") } }
    /// VoiceSelection id used for navigation prompts.
    var navigationVoiceID: String { didSet { defaults.set(navigationVoiceID, forKey: "navigationVoiceID") } }
    var speechRate: Double { didSet { defaults.set(speechRate, forKey: "speechRate") } }
    var navigationVolume: Double { didSet { defaults.set(navigationVolume, forKey: "navigationVolume") } }
    var allowNetwork: Bool { didSet { defaults.set(allowNetwork, forKey: "allowNetwork") } }
    var allowModelDownloads: Bool { didSet { defaults.set(allowModelDownloads, forKey: "allowModelDownloads") } }
    var processingPreset: ProcessingPreset { didSet { defaults.set(processingPreset.rawValue, forKey: "processingPreset") } }
    var biometricLock: Bool { didSet { defaults.set(biometricLock, forKey: "biometricLock") } }
    var avoidTolls: Bool { didSet { defaults.set(avoidTolls, forKey: "avoidTolls") } }
    var avoidHighways: Bool { didSet { defaults.set(avoidHighways, forKey: "avoidHighways") } }
    var keepLocationHistory: Bool { didSet { defaults.set(keepLocationHistory, forKey: "keepLocationHistory") } }
    var assistantMemory: Bool { didSet { defaults.set(assistantMemory, forKey: "assistantMemory") } }
    var privateTravelSearch: Bool { didSet { defaults.set(privateTravelSearch, forKey: "privateTravelSearch") } }
    var customPhrases: AnnouncementPlanner.CustomPhrases { didSet { save(customPhrases, "customPhrases") } }
    var pronunciation: PronunciationDictionary { didSet { save(pronunciation, "pronunciation") } }
    var vehicle: VehicleProfile { didSet { save(vehicle, "vehicle") } }
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: "onboarded") } }
    /// Battery thresholds for Eco and Critical modes (application defaults, user-adjustable).
    var powerThresholds: PowerThresholds { didSet { save(powerThresholds, "powerThresholds") } }

    init() {
        let d = UserDefaults.standard
        units = DistanceUnits(rawValue: d.string(forKey: "units") ?? "") ?? (Locale.current.measurementSystem == .metric ? .metric : .imperial)
        announcementStyle = AnnouncementStyle(rawValue: d.string(forKey: "announcementStyle") ?? "") ?? .standard
        navigationVoiceID = d.string(forKey: "navigationVoiceID") ?? VoiceSelection.systemDefaultID
        speechRate = d.object(forKey: "speechRate") as? Double ?? 0.5
        navigationVolume = d.object(forKey: "navigationVolume") as? Double ?? 1.0
        allowNetwork = d.object(forKey: "allowNetwork") as? Bool ?? true
        allowModelDownloads = d.object(forKey: "allowModelDownloads") as? Bool ?? true
        processingPreset = ProcessingPreset(rawValue: d.string(forKey: "processingPreset") ?? "") ?? .balanced
        biometricLock = d.bool(forKey: "biometricLock")
        avoidTolls = d.bool(forKey: "avoidTolls")
        avoidHighways = d.bool(forKey: "avoidHighways")
        keepLocationHistory = d.object(forKey: "keepLocationHistory") as? Bool ?? true
        assistantMemory = d.bool(forKey: "assistantMemory")
        privateTravelSearch = d.bool(forKey: "privateTravelSearch")
        customPhrases = Self.load(AnnouncementPlanner.CustomPhrases.self, "customPhrases") ?? .init()
        pronunciation = Self.load(PronunciationDictionary.self, "pronunciation") ?? .init()
        vehicle = Self.load(VehicleProfile.self, "vehicle") ?? VehicleProfile.presets[0]
        hasCompletedOnboarding = d.bool(forKey: "onboarded")
        powerThresholds = Self.load(PowerThresholds.self, "powerThresholds") ?? .default
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        if let data = try? JSONEncoder().encode(v) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ t: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func resetAll() {
        if let id = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: id) }
    }
}
