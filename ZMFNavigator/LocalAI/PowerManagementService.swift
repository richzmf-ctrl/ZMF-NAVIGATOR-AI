import Foundation
import UIKit
import os
import Observation
import ZMFCore

/// Single source of truth for battery, charging, Low Power Mode, thermal state,
/// memory and storage. Battery monitoring is enabled before the first read, and
/// values refresh on the matching iOS notifications.
///
/// UIDevice.batteryLevel is a fraction (0.75 = 75 %) or -1.0 when unavailable
/// (e.g. the Simulator, or right after monitoring is enabled). Unavailable is
/// reported as unknown, never as 0 %.
@MainActor
@Observable
final class PowerManagementService {
    private(set) var conditions = DeviceConditions(battery: nil, charge: .unknown)
    private(set) var lastMemoryWarning: Date?
    private(set) var lastRefresh = Date()
    @ObservationIgnored var isNavigating: @MainActor () -> Bool = { false }
    /// Called on a system memory warning so idle models can be released.
    @ObservationIgnored var onMemoryWarning: (@MainActor () async -> Void)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var timer: Timer?

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        refresh()
        let nc = NotificationCenter.default
        let names: [Notification.Name] = [
            UIDevice.batteryLevelDidChangeNotification,
            UIDevice.batteryStateDidChangeNotification,
            .NSProcessInfoPowerStateDidChange,
            ProcessInfo.thermalStateDidChangeNotification,
        ]
        for name in names {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
        observers.append(nc.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.lastMemoryWarning = Date()
                self.refresh()
                await self.onMemoryWarning?()
            }
        })
        // Memory and storage have no change notifications; sample them slowly.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    static func thermalLevel(_ s: ProcessInfo.ThermalState) -> ThermalLevel {
        switch s {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .fair
        }
    }

    static func chargeState(_ s: UIDevice.BatteryState) -> ChargeState {
        switch s {
        case .unknown: return .unknown
        case .unplugged: return .unplugged
        case .charging: return .charging
        case .full: return .full
        @unknown default: return .unknown
        }
    }

    func refresh() {
        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
        let available = os_proc_available_memory()
        conditions = DeviceConditions(
            thermal: Self.thermalLevel(ProcessInfo.processInfo.thermalState),
            battery: BatteryInterpretation.fraction(fromRaw: device.batteryLevel),
            charge: Self.chargeState(device.batteryState),
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            isNavigating: isNavigating(),
            // os_proc_available_memory returns 0 where it is not supported: unknown, not "no memory".
            availableMemoryMB: available > 0 ? Double(available) / 1_048_576 : nil,
            freeStorageMB: Double(AppFiles.freeSpaceBytes) / 1_048_576
        )
        lastRefresh = Date()
    }

    var mode: PowerMode { PowerPolicy.mode(conditions) }
}
