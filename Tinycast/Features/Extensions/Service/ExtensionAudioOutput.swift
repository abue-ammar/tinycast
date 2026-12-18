import CoreAudio
import Foundation

nonisolated enum ExtensionAudioOutput {
    @concurrent static func devices() async throws -> [ExtensionWire.AudioOutput] {
        let system = AudioHardwareSystem.shared
        let current = try system.defaultOutputDevice?.uid
        var outputs: [ExtensionWire.AudioOutput] = []
        for device in try system.devices {
            try Task.checkCancellation()
            do {
                guard try device.canBeDefaultOutputDevice else { continue }
                let uid = try device.uid
                outputs.append(.init(uid: uid, name: try device.name, isDefault: uid == current))
            } catch let error as AudioHardwareError where failure(error) == .deviceUnavailable {
                continue
            }
        }
        return outputs
    }

    @concurrent static func select(uid: String) async throws {
        let system = AudioHardwareSystem.shared
        guard !uid.isEmpty, let device = try system.device(forUID: uid), try device.canBeDefaultOutputDevice
        else { throw ExtensionWire.HostCallError.deviceUnavailable }
        try Task.checkCancellation()
        try system.setDefaultOutputDevice(device)
    }

    static func failure(_ error: AudioHardwareError) -> ExtensionWire.HostCallError {
        switch error.error {
        case kAudioHardwareBadDeviceError, kAudioHardwareBadObjectError: .deviceUnavailable
        case kAudioDevicePermissionsError: .permissionOff
        default: .failure(message: "Core Audio could not complete the output device request.")
        }
    }
}
