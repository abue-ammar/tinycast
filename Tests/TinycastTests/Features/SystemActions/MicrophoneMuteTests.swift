import CoreAudio
import Foundation
import SwiftUI
import Synchronization
import Testing

@testable import Tinycast

extension SystemActionsSuite {
    @Suite("Microphone Mute")
    struct MicrophoneMuteTests {
        /// `device` is where the mute is read and written: the input that was default when it began.
        struct Toggle: Sendable, CustomTestStringConvertible {
            let name: String
            let microphone: FakeMicrophone.State
            let muted: Bool
            var device: AudioDeviceID = 78
            var testDescription: String { name }
        }

        @Test(arguments: [
            Toggle(name: "an unmuted input mutes", microphone: .init(), muted: true),
            Toggle(name: "a muted input unmutes", microphone: .init(muted: 1), muted: false),
            Toggle(name: "a slow device confirms late", microphone: .init(delayedReads: 2), muted: true),
            Toggle(
                name: "a default input switch mid-toggle reads back from the written device",
                microphone: .init(nextDefaultDevice: 99), muted: true),
            Toggle(
                name: "the next toggle follows the new input", microphone: .init(device: 99, muted: 1),
                muted: false,
                device: 99)
        ])
        func aToggleConfirmsOnTheDefaultInput(_ toggle: Toggle) async throws {
            let microphone = FakeMicrophone(toggle.microphone)
            let feedback = try await SystemActionRunner.toggleMicrophoneMute(audio: microphone.properties)
            let state = microphone.state
            #expect(feedback == .microphone(muted: toggle.muted))
            #expect(state.muted == (toggle.muted ? 1 : 0))
            #expect(state.writes == [toggle.muted ? 1 : 0])
            #expect(state.defaultLookups == 1)
            #expect(!state.controlDevices.isEmpty)
            #expect(state.controlDevices.allSatisfy { $0 == toggle.device })
            #expect(!state.touchedAnotherProperty)
        }

        @MainActor
        @Test(arguments: InterfaceSize.allCases)
        func microphoneAndSpeakerFeedbackFitTheSameHUD(_ size: InterfaceSize) {
            let metrics = size.metrics
            let state = VolumeHUDView.State()
            let hud = VolumeHUDView(state: state).environment(\.metrics, metrics)
            let expected = CGSize(width: metrics.size.hudWidth, height: metrics.size.hudHeight)
            for audio in [
                SystemActionFeedback.Audio.output(level: 0.5, muted: false),
                .microphone(muted: true), .microphone(muted: false)
            ] {
                state.audio = audio
                #expect(NSHostingView(rootView: hud).fittingSize == expected)
            }
        }

        struct Failure: Sendable, CustomTestStringConvertible {
            let microphone: FakeMicrophone.State
            let message: String
            var writes = 0
            var testDescription: String { message }
        }

        @Test(arguments: [
            Failure(microphone: .init(device: kAudioObjectUnknown), message: "No audio input device"),
            Failure(microphone: .init(lookupStatus: -1), message: "No audio input device"),
            Failure(microphone: .init(hasMute: false), message: "does not support software mute"),
            Failure(microphone: .init(settable: false), message: "controlled externally"),
            Failure(microphone: .init(readStatus: -2), message: "could not read microphone mute"),
            Failure(
                microphone: .init(writeStatus: -3), message: "could not change microphone mute", writes: 1),
            Failure(microphone: .init(appliesWrite: false), message: "did not confirm", writes: 1)
        ])
        func anUnconfirmedChangeFailsWithItsReason(_ failure: Failure) async {
            let microphone = FakeMicrophone(failure.microphone)
            let error = await #expect(throws: SystemActionFailure.self) {
                try await SystemActionRunner.toggleMicrophoneMute(audio: microphone.properties)
            }
            #expect(error?.message.contains(failure.message) == true)
            let state = microphone.state
            #expect(state.writes.count == failure.writes)
            #expect(!state.touchedAnotherProperty)
        }
    }
}

final class FakeMicrophone: Sendable {
    struct State: Sendable {
        var device: AudioDeviceID = 78
        var muted: UInt32 = 0
        var hasMute = true
        var settable = true
        var lookupStatus: OSStatus = noErr
        var readStatus: OSStatus = noErr
        var writeStatus: OSStatus = noErr
        var appliesWrite = true
        var delayedReads = 0
        var nextDefaultDevice: AudioDeviceID?
        var pendingMute: UInt32?
        var defaultLookups = 0
        var controlDevices: [AudioDeviceID] = []
        var writes: [UInt32] = []
        var touchedAnotherProperty = false

        mutating func control(_ device: AudioDeviceID, _ address: AudioObjectPropertyAddress) {
            controlDevices.append(device)
            if address.mSelector != kAudioDevicePropertyMute
                || address.mScope != kAudioDevicePropertyScopeInput
                || address.mElement != kAudioObjectPropertyElementMain
            {
                touchedAnotherProperty = true
            }
        }
    }

    private let held: Mutex<State>

    init(_ state: State) {
        held = Mutex(state)
    }

    var state: State { held.withLock { $0 } }

    var properties: SystemActionRunner.AudioProperties {
        SystemActionRunner.AudioProperties(
            get: { [self] in read($0, $1.pointee, into: $5) },
            has: { [self] device, address in
                held.withLock {
                    $0.control(device, address.pointee)
                    return $0.hasMute
                }
            },
            isSettable: { [self] device, address, settable in
                held.withLock {
                    $0.control(device, address.pointee)
                    settable.pointee = DarwinBoolean($0.settable)
                    return noErr
                }
            },
            set: { [self] device, address, _, _, _, data in
                held.withLock {
                    $0.control(device, address.pointee)
                    let value = data.load(as: UInt32.self)
                    $0.writes.append(value)
                    if $0.writeStatus == noErr { $0.pendingMute = value }
                    if let next = $0.nextDefaultDevice { $0.device = next }
                    return $0.writeStatus
                }
            })
    }

    private func read(
        _ object: AudioObjectID, _ address: AudioObjectPropertyAddress, into data: UnsafeMutableRawPointer
    ) -> OSStatus {
        held.withLock { state in
            if address.mSelector == kAudioHardwarePropertyDefaultInputDevice {
                state.defaultLookups += 1
                if object != kAudioObjectSystemObject || address.mScope != kAudioObjectPropertyScopeGlobal
                    || address.mElement != kAudioObjectPropertyElementMain
                {
                    state.touchedAnotherProperty = true
                }
                data.storeBytes(of: state.device, as: AudioDeviceID.self)
                return state.lookupStatus
            }
            state.control(object, address)
            if let pending = state.pendingMute, state.appliesWrite {
                if state.delayedReads == 0 {
                    state.muted = pending
                } else {
                    state.delayedReads -= 1
                }
            }
            data.storeBytes(of: state.muted, as: UInt32.self)
            return state.readStatus
        }
    }
}
