import CoreAudio
import Foundation

extension SystemActionRunner {
    /// The four CoreAudio calls the toggle makes, so a suite can stand in for the hardware.
    struct AudioProperties: Sendable {
        let get:
            @Sendable (
                AudioObjectID, UnsafePointer<AudioObjectPropertyAddress>, UInt32, UnsafeRawPointer?,
                UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer
            ) -> OSStatus
        let has: @Sendable (AudioObjectID, UnsafePointer<AudioObjectPropertyAddress>) -> Bool
        let isSettable:
            @Sendable (
                AudioObjectID, UnsafePointer<AudioObjectPropertyAddress>, UnsafeMutablePointer<DarwinBoolean>
            ) -> OSStatus
        let set:
            @Sendable (
                AudioObjectID, UnsafePointer<AudioObjectPropertyAddress>, UInt32, UnsafeRawPointer?, UInt32,
                UnsafeRawPointer
            ) -> OSStatus

        static let system = AudioProperties(
            get: { AudioObjectGetPropertyData($0, $1, $2, $3, $4, $5) },
            has: { AudioObjectHasProperty($0, $1) },
            isSettable: { AudioObjectIsPropertySettable($0, $1, $2) },
            set: { AudioObjectSetPropertyData($0, $1, $2, $3, $4, $5) })
    }

    @concurrent static func toggleMicrophoneMute(
        audio: AudioProperties = .system
    ) async throws -> SystemActionFeedback.Audio {
        var deviceAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let deviceStatus = audio.get(
            AudioObjectID(kAudioObjectSystemObject), &deviceAddress, 0, nil, &size, &device)
        guard deviceStatus == noErr, device != kAudioObjectUnknown else {
            throw SystemActionFailure(String(localized: "No audio input device is available."))
        }

        var address = microphoneMuteAddress
        guard audio.has(device, &address) else {
            throw SystemActionFailure(
                String(localized: "The current microphone does not support software mute."))
        }
        var settable = DarwinBoolean(false)
        let controlStatus = audio.isSettable(device, &address, &settable)
        guard controlStatus == noErr, settable.boolValue else {
            throw SystemActionFailure(
                String(localized: "The current microphone mute is controlled externally."))
        }

        let muted = try !microphoneMuted(on: device, audio: audio)
        var value: UInt32 = muted ? 1 : 0
        try Task.checkCancellation()
        let status = audio.set(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        guard status == noErr else {
            throw SystemActionFailure(
                String(localized: "macOS could not change microphone mute (error \(String(status)))."))
        }

        // CoreAudio applies property writes asynchronously, so feedback waits for the device.
        for _ in 0..<10 {
            if try microphoneMuted(on: device, audio: audio) == muted { return .microphone(muted: muted) }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard try microphoneMuted(on: device, audio: audio) == muted else {
            throw SystemActionFailure(
                String(localized: "The microphone did not confirm the mute change. Try again."))
        }
        return .microphone(muted: muted)
    }

    nonisolated private static var microphoneMuteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
    }

    nonisolated private static func microphoneMuted(
        on device: AudioDeviceID, audio: AudioProperties
    ) throws -> Bool {
        var address = microphoneMuteAddress
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = audio.get(device, &address, 0, nil, &size, &value)
        guard status == noErr else {
            throw SystemActionFailure(
                String(localized: "macOS could not read microphone mute (error \(String(status)))."))
        }
        return value != 0
    }
}
