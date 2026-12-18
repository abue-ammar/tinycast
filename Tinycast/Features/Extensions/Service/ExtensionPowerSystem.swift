import AppKit
import CoreFoundation
import IOKit.ps
import IOKit.pwr_mgt
import os

@MainActor
enum ExtensionPowerSystem {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "Extensions")

    static func onACPower() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return source as String == kIOPSACPowerValue
    }

    @concurrent static func batteryStatus() async throws -> ExtensionWire.BatteryStatus? {
        let unavailable = ExtensionWire.HostCallError.failure(message: "Battery status is unavailable.")
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { throw unavailable }
        for source in sources {
            guard
                let fields = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any]
            else { throw unavailable }
            if let battery = try batteryStatus(fields) { return battery }
        }
        return nil
    }

    nonisolated static func batteryStatus(_ fields: [String: Any]) throws -> ExtensionWire.BatteryStatus? {
        guard fields[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
            fields[kIOPSIsPresentKey] as? Bool != false
        else { return nil }
        guard let current = fields[kIOPSCurrentCapacityKey] as? Int,
            let maximum = fields[kIOPSMaxCapacityKey] as? Int, maximum > 0, (0...maximum).contains(current),
            let state = fields[kIOPSPowerSourceStateKey] as? String,
            state == kIOPSACPowerValue || state == kIOPSBatteryPowerValue,
            let charging = fields[kIOPSIsChargingKey] as? Bool
        else { throw ExtensionWire.HostCallError.failure(message: "Battery status is unavailable.") }
        let onAC = state == kIOPSACPowerValue
        let minutes = fields[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
        return .init(
            percentage: Int((Double(current) / Double(maximum) * 100).rounded()),
            onACPower: onAC, isCharging: charging,
            minutesRemaining: minutes.flatMap { $0 > 0 && (charging || !onAC) ? $0 : nil })
    }

    static func acquire(_ mode: ExtensionWire.PowerMode, extensionID: String) -> UInt32? {
        let type =
            switch mode {
            case .idleSystem: "PreventUserIdleSystemSleep"
            case .idleDisplay: "PreventUserIdleDisplaySleep"
            case .idleDisk: "PreventDiskIdle"
            }
        var assertion: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Tinycast extension: \(extensionID)" as CFString, &assertion)
        guard result == kIOReturnSuccess else {
            logger.error("Failed to acquire \(type, privacy: .public): \(result)")
            return nil
        }
        return assertion
    }

    static func release(_ assertion: UInt32) {
        let result = IOPMAssertionRelease(assertion)
        if result != kIOReturnSuccess {
            logger.error("Failed to release extension power assertion: \(result)")
        }
    }

    static func applications() -> [ExtensionWire.PowerApplication] {
        var names: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            guard let id = app.bundleIdentifier, id.utf8.count <= 255 else { continue }
            names[id] = String((app.localizedName ?? id).prefix(128))
        }
        let sorted = names.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
        return sorted.prefix(256).map { .init(bundleID: $0.key, name: $0.value) }
    }

    static func observe(_ scheduler: ExtensionPowerScheduler) -> CFRunLoopSource? {
        let source = IOPSNotificationCreateRunLoopSource(
            { context in
                guard let context else { return }
                MainActor.assumeIsolated {
                    Unmanaged<ExtensionPowerScheduler>.fromOpaque(context).takeUnretainedValue().reconcile()
                }
            }, Unmanaged.passUnretained(scheduler).toOpaque()
        )?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        return source
    }
}
