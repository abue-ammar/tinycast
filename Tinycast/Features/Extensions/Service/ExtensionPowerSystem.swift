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
