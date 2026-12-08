import Foundation
import UIKit
import os
import Observation
import ZMFCore

/// Samples device conditions for the AI resource manager (ZMFCore.ResourcePolicy).
@MainActor
@Observable
final class ResourceMonitor {
    private(set) var conditions = DeviceConditions()
    @ObservationIgnored var isNavigating: @MainActor () -> Bool = { false }
    @ObservationIgnored private var timer: Timer?
    /// Large models currently loaded/running (admission control: one at a time).
    private(set) var activeLargeJobs = 0

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func sample() {
        let thermal: ThermalLevel
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = .nominal
        case .fair: thermal = .fair
        case .serious: thermal = .serious
        case .critical: thermal = .critical
        @unknown default: thermal = .fair
        }
        let battery = UIDevice.current.batteryLevel
        let state = UIDevice.current.batteryState
        conditions = DeviceConditions(
            thermal: thermal,
            batteryLevel: Double(battery),
            isCharging: state == .charging || state == .full,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            isNavigating: isNavigating(),
            availableMemoryMB: Double(os_proc_available_memory()) / 1_048_576,
            freeStorageMB: Double(AppFiles.freeSpaceBytes) / 1_048_576
        )
    }

    func decide(_ w: WorkloadKind, preset: ProcessingPreset) -> ResourceDecision {
        sample()
        return ResourcePolicy.decide(w, preset: preset, conditions: conditions, activeLargeModels: activeLargeJobs)
    }

    /// Runs `work` if the policy allows it, holding a large-model slot while it runs.
    func run<T>(_ w: WorkloadKind, preset: ProcessingPreset, _ work: () async throws -> T) async throws -> T {
        let d = decide(w, preset: preset)
        guard d.allowed else { throw NSError(domain: "ZMF.Resources", code: 1, userInfo: [NSLocalizedDescriptionKey: d.reason ?? "Paused by the resource manager."]) }
        let large = w == .languageModel || w == .speechSynthesis || w == .voiceCloning
        if large { activeLargeJobs += 1 }
        defer { if large { activeLargeJobs -= 1 } }
        if d.throttleSeconds > 0 { try? await Task.sleep(for: .seconds(d.throttleSeconds)) }
        return try await work()
    }
}
