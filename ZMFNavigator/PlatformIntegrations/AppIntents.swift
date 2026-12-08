import AppIntents
import Foundation

/// Hand-off from App Intents (which may run before the UI exists) to the app.
final class IntentInbox: @unchecked Sendable {
    static let shared = IntentInbox()
    private let lock = NSLock()
    private var pending: PendingIntent?

    func put(_ p: PendingIntent) { lock.lock(); pending = p; lock.unlock() }
    func take() -> PendingIntent? { lock.lock(); defer { pending = nil; lock.unlock() }; return pending }
}

struct NavigateHomeIntent: AppIntent {
    static let title: LocalizedStringResource = "Navigate Home"
    static let description = IntentDescription("Opens ZMF Navigator with a route preview to your saved Home.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        IntentInbox.shared.put(.navigateHome)
        return .result()
    }
}

struct PlayStationIntent: AppIntent {
    static let title: LocalizedStringResource = "Play ZMF Radio Station"
    static let openAppWhenRun = true

    @Parameter(title: "Station", default: "favorite")
    var station: String

    func perform() async throws -> some IntentResult {
        IntentInbox.shared.put(.playStation(station))
        return .result()
    }
}

struct AskJarvisIntent: AppIntent {
    static let title: LocalizedStringResource = "Open J.A.R.V.I.S."
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        IntentInbox.shared.put(.askJarvis)
        return .result()
    }
}

struct ZMFShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NavigateHomeIntent(), phrases: ["Navigate home with \(.applicationName)", "Take me home with \(.applicationName)"],
                    shortTitle: "Navigate Home", systemImageName: "house.fill")
        AppShortcut(intent: PlayStationIntent(), phrases: ["Play my \(.applicationName) station", "Start \(.applicationName) radio"],
                    shortTitle: "Play Radio", systemImageName: "dot.radiowaves.left.and.right")
        AppShortcut(intent: AskJarvisIntent(), phrases: ["Open J.A.R.V.I.S. in \(.applicationName)"],
                    shortTitle: "J.A.R.V.I.S.", systemImageName: "sparkles")
    }
}
