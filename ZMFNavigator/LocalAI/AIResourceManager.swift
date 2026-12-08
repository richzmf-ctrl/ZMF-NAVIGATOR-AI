import Foundation
import Observation
import ZMFCore

enum ResourceError: LocalizedError {
    case denied(String)
    var errorDescription: String? {
        switch self { case .denied(let m): return m }
    }
}

/// Central admission control for on-device AI work.
///
/// - Neural models (language model, voice generation, voice enrollment) run one at a
///   time: later jobs wait in a FIFO queue instead of failing.
/// - Jobs that the power policy pauses (thermal, critical battery) wait and resume
///   automatically; the reason is published for the UI. Cancelling the task stops
///   the wait.
/// - Memory warnings and Eco conditions release idle models.
@MainActor
@Observable
final class AIResourceManager {
    let power: PowerManagementService
    let settings: AppSettings

    private(set) var activeJob: String?
    private(set) var queuedJobs = 0
    private(set) var pausedReason: String?
    private(set) var lastError: String?
    private(set) var lastSuccess: Date?
    private(set) var lastDecision: GenerationDecision?

    /// Model releasers, called with the workload about to run; each releases its
    /// model if it is not needed for that workload.
    @ObservationIgnored var releasers: [@MainActor (WorkloadKind?) async -> Void] = []
    @ObservationIgnored private var heavyBusy = false
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []

    init(power: PowerManagementService, settings: AppSettings) {
        self.power = power
        self.settings = settings
        power.onMemoryWarning = { [weak self] in await self?.releaseIdle(for: nil) }
    }

    var conditions: DeviceConditions { power.conditions }

    func decide(_ w: WorkloadKind, size: JobSize) -> GenerationDecision {
        power.refresh()
        let d = PowerPolicy.decide(w, size: size, preset: settings.processingPreset, conditions: power.conditions,
                                   thresholds: settings.powerThresholds)
        lastDecision = d
        return d
    }

    /// Releases every model not needed for `workload` (all of them when nil).
    func releaseIdle(for workload: WorkloadKind?) async {
        for r in releasers { await r(workload) }
    }

    private func acquireHeavySlot() async {
        if !heavyBusy { heavyBusy = true; return }
        queuedJobs += 1
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in waiters.append(c) }
        queuedJobs -= 1
        // The slot was handed over by releaseHeavySlot; heavyBusy stays true.
    }

    private func releaseHeavySlot() {
        if waiters.isEmpty { heavyBusy = false } else { waiters.removeFirst().resume() }
    }

    /// Runs `work` when the policy allows it. Waits while paused, throws when denied.
    func run<T>(_ w: WorkloadKind, size: JobSize, label: String? = nil, _ work: () async throws -> T) async throws -> T {
        var d = decide(w, size: size)
        while d.verdict == .pause {
            pausedReason = d.reason
            do { try await Task.sleep(for: .seconds(5)) } catch { pausedReason = nil; throw error }
            d = decide(w, size: size)
        }
        pausedReason = nil
        if d.verdict == .deny {
            let reason = d.reason ?? "This job can't run right now."
            lastError = reason
            throw ResourceError.denied(reason)
        }
        let heavy = w.isHeavyModel
        if heavy { await acquireHeavySlot() }
        defer { if heavy { releaseHeavySlot() } ; activeJob = nil }
        try Task.checkCancellation()
        activeJob = label ?? w.displayName
        if d.releaseIdleModels { await releaseIdle(for: w) }
        if d.throttleSeconds > 0 { try await Task.sleep(for: .seconds(d.throttleSeconds)) }
        do {
            let result = try await work()
            lastSuccess = Date()
            return result
        } catch {
            if !(error is CancellationError) { lastError = error.localizedDescription }
            throw error
        }
    }

    /// Current chunk size for text-to-speech, from the live policy.
    var synthesisChunkCharacters: Int { decide(.speechSynthesis, size: .standard).maxChunkCharacters }
}
