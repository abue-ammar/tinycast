import AppKit
import Carbon.HIToolbox
import CoreAudio
import EventKit
import IOKit.ps
import Testing

@testable import Tinycast

extension ExtensionsSuite.Runtime {
    @MainActor
    @Suite("Host Calls")
    struct ExtensionHostCallTests {
        private final class Effects {
            var pasted: [String] = []
            var filePastes: [pid_t] = []
            var messages: [String] = []
            var selectionReads = 0
            var pickerSelection: [URL]?
            var permissionSettingsOpened = 0
            var settingsOpened: [String] = []
            var launches:
                [(
                    command: ExtensionCommandID, arguments: [String: String], context: String?,
                    inBackground: Bool
                )] =
                    []
            var subtitles: [ExtensionCommandID: String?] = [:]
            var invalidated: [ExtensionCommandID] = []
        }

        private static let caller = ExtensionCommandID(extensionID: "hello", command: "log-run")
        private let effects = Effects()
        private let scratch: ScratchDirectory
        private let deadlines: ExtensionDeadlineScheduler
        private let power: ExtensionPowerScheduler
        private let authorization: ExtensionAuthorizationManager
        private let installed: InstalledExtensionStore
        private let files: ExtensionFileAccess

        init() throws {
            scratch = try ScratchDirectory("extension-host-calls")
            deadlines = ExtensionDeadlineScheduler(
                fileURL: scratch.url.appending(path: "deadlines.json"),
                notify: { _, _, _ in Issue.record("Unexpected notification") }, onChange: {})
            deadlines.setExtensions([Self.caller.extensionID: "Hello"])
            power = ExtensionPowerScheduler(
                fileURL: scratch.url.appending(path: "power.json"), runningBundleIDs: { [] },
                acquire: { _, _ in 1 }, release: { _ in }, observePower: { _ in nil })
            power.setExtensions([Self.caller.extensionID])
            installed = InstalledExtensionStore(
                fileURL: scratch.url.appending(path: "installed.json"),
                keychain: KeychainSecretStore(scope: UUID().uuidString))
            authorization = ExtensionAuthorizationManager(
                installed: installed,
                openBrowser: { _ in
                    Issue.record("Unexpected authorization browser")
                    return false
                },
                presentDeviceCode: { _, _, _ in
                    Issue.record("Unexpected device authorization")
                    return nil
                }, onAccountChanged: { _ in })
            files = ExtensionFileAccess(
                installed: installed,
                pick: { [effects] _, _, _ in
                    guard let selection = effects.pickerSelection else {
                        Issue.record("Unexpected file picker")
                        return []
                    }
                    return selection
                },
                readFinder: { _ in throw NSError(domain: NSOSStatusErrorDomain, code: -1743) },
                confirmTrash: { _ in false })
        }

        private func runner(
            trusted: Bool, selection: String? = nil, launches: Bool = true,
            presentConfirmation: @escaping ExtensionHostCallRunner.ConfirmationPresenter = { _, _, _, _ in nil
            }
        ) -> ExtensionHostCallRunner {
            ExtensionHostCallRunner(
                closePalette: {},
                openPermissionSettings: { [effects] in effects.permissionSettingsOpened += 1 },
                openSettings: { [effects] in effects.settingsOpened.append($0) },
                launch: { [effects] in
                    effects.launches.append(($0, $1, $2, $3))
                    return launches
                },
                setSubtitle: { [effects] in effects.subtitles[$0] = $1 },
                invalidateMenuBar: { [effects] in
                    effects.invalidated.append($0)
                    return $0.command == "clock"
                },
                showMessage: { [effects] in effects.messages.append($0) },
                presentConfirmation: presentConfirmation,
                presentToast: { _, _, _ in {} },
                deadlines: deadlines,
                power: power,
                authorization: authorization,
                files: files,
                pasteTarget: { .external(Fixture.hostApplication) },
                paste: { [effects] text, target in
                    #expect(target.externalApp == .current)
                    effects.pasted.append(text)
                },
                selectedText: { [effects] in
                    guard trusted else { return .denied }
                    effects.selectionReads += 1
                    return selection.map(AccessibilityText.Selection.text) ?? .empty
                },
                canPaste: { $0 == .current && trusted }, authorizeDeadlineNotifications: { false })
        }

        #if DEBUG
            enum DisableScope: CaseIterable { case all, developerMode, oneExtension }

            @Test(.timeLimit(.minutes(1)), arguments: DisableScope.allCases)
            func disablingRevokesHostCallsAndDropsQueuedRuns(_ scope: DisableScope) async throws {
                let (manager, bundle) = try await fixtureExtension(commands: [
                    .init(name: "revoke", title: "Revoke", mode: .view),
                    .init(name: "queued", title: "Queued", mode: .noView)
                ])
                let running = try #require(manager.run(bundle, command: "revoke", reason: .user))
                defer { manager.setEnabled(false) }
                for await settled in Observations({ running.revision > 0 || running.state == .gone })
                where settled { break }
                try #require(running.state == .running)
                #expect(manager.developerLog(for: bundle.id)?.commandTitle == "Revoke")
                let queued = try #require(manager.run(bundle, command: "queued", reason: .command))
                #expect(queued.state == .spawning)

                switch scope {
                case .all:
                    manager.setEnabled(false)
                case .developerMode:
                    manager.setDeveloperMode(false)
                    #expect(manager.isEnabled)
                case .oneExtension:
                    try manager.setEnabled(false, for: bundle.id)
                    #expect(manager.isEnabled && manager.isDeveloperModeOn)
                    #expect(!installed.record(for: bundle.id).isEnabled)
                    #expect(installed.record(for: "other").isEnabled)
                    #expect(manager.run(bundle, command: "queued", reason: .schedule) == nil)
                }

                #expect(manager.developerLog(for: bundle.id) == nil)
                #expect(manager.run(bundle, command: "revoke", reason: .user) == nil)
                #expect(queued.state == .gone)
                manager.setEnabled(true)
                manager.setDeveloperMode(true)
                try manager.setEnabled(true, for: bundle.id)
                #expect(manager.developerLog(for: bundle.id) == nil)
                for await state in Observations({ running.state }) where state == .gone { break }
                #expect(effects.messages.isEmpty)
                #expect(manager.workerProcessIdentifiers.isEmpty)
            }

            @Test(.timeLimit(.minutes(1)))
            func aFailedDisableLeavesTheExtensionRunnable() async throws {
                let (manager, bundle) = try await fixtureExtension(commands: [
                    .init(name: "finish", title: "Finish", mode: .noView)
                ])
                defer { manager.setEnabled(false) }
                try FileManager.default.createDirectory(
                    at: scratch.url.appending(path: "installed.json"), withIntermediateDirectories: false)
                #expect(throws: (any Error).self) { try manager.setEnabled(false, for: bundle.id) }
                #expect(installed.record(for: bundle.id).isEnabled)
                let run = try #require(manager.run(bundle, command: "finish", reason: .user))
                for await state in Observations({ run.state }) where state == .gone { break }
                #expect(effects.messages == ["Finished"])
                #expect(manager.workerProcessIdentifiers.isEmpty)
            }

            @Test(.timeLimit(.minutes(1)))
            func dismissingAQueuedCommandLeavesTheExtensionAvailable() async throws {
                let (manager, bundle) = try await fixtureExtension(commands: [
                    .init(name: "revoke", title: "Revoke", mode: .view),
                    .init(name: "queued", title: "Queued", mode: .view),
                    .init(name: "finish", title: "Finish", mode: .noView)
                ])
                defer { manager.setEnabled(false) }
                let running = try #require(manager.run(bundle, command: "revoke", reason: .user))
                for await settled in Observations({ running.revision > 0 || running.state == .gone })
                where settled { break }
                try #require(running.state == .running)

                running.stop(.closed)
                let queued = try #require(manager.run(bundle, command: "queued", reason: .user))
                try #require(queued.state == .spawning)
                queued.stop(.closed)
                #expect(queued.state == .gone)
                #expect(running.state == .stopping)
                for await state in Observations({ running.state }) where state == .gone { break }

                let next = try #require(manager.run(bundle, command: "finish", reason: .user))
                try #require(next.state == .running)
                for await state in Observations({ next.state }) where state == .gone { break }
                #expect(effects.messages == ["closed", "Finished"])
                #expect(manager.workerProcessIdentifiers.isEmpty)
            }

            @Test(.timeLimit(.minutes(1)))
            func temporaryFileTargetsExpireWithTheRunningWorker() async throws {
                let (manager, bundle) = try await fixtureExtension(commands: [
                    .init(name: "revoke", title: "Revoke", mode: .view)
                ])
                defer { manager.setEnabled(false) }
                let running = try #require(manager.run(bundle, command: "revoke", reason: .user))
                for await settled in Observations({ running.revision > 0 || running.state == .gone })
                where settled { break }
                try #require(running.state == .running)
                let file = scratch.url.appending(path: "input.txt")
                try Data("text".utf8).write(to: file)
                effects.pickerSelection = [file]
                let call = runner(trusted: false).perform(
                    .selectFiles(.filePicker), from: .init(extensionID: bundle.id, command: "revoke"),
                    showsUI: true, permissions: [.fileAccess])
                guard case .asyncReply(true, _, let pick) = call,
                    case .success(.text(let text)) = await pick()
                else { Issue.record("Expected a foreground selection"); return }
                let items = try JSONDecoder().decode(
                    [ExtensionWire.FileSelection].self, from: Data(text.utf8))
                guard case .selected(let url, let target) = items.first else {
                    Issue.record("Missing selection")
                    return
                }
                #expect(try await files.selected(target, for: bundle.id) == url)
                running.stop(.closed)
                for await state in Observations({ running.state }) where state == .gone { break }
                #expect(try await files.selected(target, for: bundle.id) == nil)
            }

            @Test(.timeLimit(.minutes(1)))
            func onlyAnExplicitStoreRevocationStopsAndDisablesAPinnedWorker() async throws {
                let (manager, bundle) = try await fixtureExtension(
                    origin: .store,
                    commands: [
                        .init(name: "revoke", title: "Revoke", mode: .view),
                        .init(name: "queued", title: "Queued", mode: .noView)
                    ])
                defer { manager.setEnabled(false) }
                var record = installed.record(for: bundle.id)
                record.isPinned = true
                try installed.save(record, for: bundle.id)
                let running = try #require(manager.run(bundle, command: "revoke", reason: .user))
                for await ready in Observations({ running.revision > 0 || running.state == .gone })
                where ready { break }
                try #require(running.state == .running)
                let queued = try #require(manager.run(bundle, command: "queued", reason: .command))
                func apply(_ version: String, revision: UInt64) {
                    let file = ExtensionIndexFile(
                        revision: revision, featured: [], extensions: [], unlisted: [bundle.id],
                        revoked: [.init(id: bundle.id, versions: [version])])
                    manager.applyRevocations(ExtensionIndex(file, host: .current), to: [bundle.id: bundle])
                }
                apply("0.9.0", revision: 1)
                #expect(running.state == .running)
                #expect(queued.state == .spawning)
                #expect(installed.record(for: bundle.id).isEnabled)
                apply(bundle.manifest.version, revision: 2)
                #expect(queued.state == .gone)
                #expect(!installed.record(for: bundle.id).isEnabled)
                #expect(installed.record(for: bundle.id).isPinned)
                for await state in Observations({ running.state }) where state == .gone { break }
                #expect(manager.workerProcessIdentifiers.isEmpty)
                try manager.setEnabled(true, for: bundle.id)
                #expect(manager.run(bundle, command: "queued", reason: .user) == nil)
                #expect(effects.messages.isEmpty)
            }

            @Test func failureToPersistADisableCannotRelaunchARevokedVersion() async throws {
                let (manager, bundle) = try await fixtureExtension(
                    origin: .store,
                    commands: [
                        .init(name: "finish", title: "Finish", mode: .noView)
                    ])
                defer { manager.setEnabled(false) }
                try FileManager.default.createDirectory(
                    at: scratch.url.appending(path: "installed.json"), withIntermediateDirectories: false)
                let file = ExtensionIndexFile(
                    revision: 1, featured: [], extensions: [],
                    revoked: [.init(id: bundle.id, versions: [bundle.manifest.version])])
                manager.applyRevocations(ExtensionIndex(file, host: .current), to: [bundle.id: bundle])
                #expect(installed.record(for: bundle.id).isEnabled)
                #expect(manager.run(bundle, command: "finish", reason: .schedule) == nil)
                #expect(manager.workerProcessIdentifiers.isEmpty)
            }

            @Test(arguments: [
                (
                    ExtensionAPIVersion(major: 0, minor: 9),
                    "Update Test Extension to run it in this version of Tinycast."
                ),
                (ExtensionAPIVersion(major: 2, minor: 0), "Test Extension needs a newer version of Tinycast.")
            ])
            func offlineLaunchIdentifiesWhichSideNeedsAnUpdate(
                _ api: ExtensionAPIVersion, _ message: String
            ) async throws {
                let (manager, bundle) = try await fixtureExtension(
                    origin: .store, api: api,
                    commands: [.init(name: "finish", title: "Finish", mode: .noView)])
                defer { manager.setEnabled(false) }
                let session = try #require(manager.run(bundle, command: "finish", reason: .user))
                #expect(session.state == .gone)
                #expect(manager.activeSession(for: bundle.id) == nil)
                #expect(effects.messages == [message])
            }

            private func fixtureExtension(
                origin: ExtensionBundle.Origin = .developer, api: ExtensionAPIVersion = .current,
                commands: [ExtensionManifest.Command]
            ) async throws -> (
                ExtensionManager, ExtensionBundle
            ) {
                let url = scratch.url.appending(path: "test-extension.tcext", directoryHint: .isDirectory)
                let manifest = ExtensionManifest(
                    api: api, id: "test-extension", name: "Test Extension", version: "1.0.0",
                    description: "Test bundle", author: .init(name: "Test", github: "test"), categories: [],
                    icon: .init(symbol: "star.fill", tint: .blue), permissions: [], preferences: [],
                    commands: commands)
                let bundle = ExtensionBundle(
                    url: url, location: url, manifest: manifest, origin: origin, iconStamp: 0)
                let executable = bundle.executableURL
                try FileManager.default.createDirectory(
                    at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
                let stub = try await NodeScript(
                    "Extensions/extension-session-stub.js", in: scratch, named: "extension-session-stub")
                try stub.writeLauncher(to: executable)

                let manager = ExtensionManager(
                    installed: installed,
                    snapshots: ExtensionSnapshotStore(fileURL: scratch.url.appending(path: "snapshots.json")),
                    hostCalls: runner(trusted: false), openSettings: { _ in },
                    showMessage: { [effects] text, _ in effects.messages.append(text) },
                    verifySignature: { _, _ in },
                    dataFolder: { [scratch] _ in scratch.url.appending(path: "data") })
                manager.setEnabled(true)
                manager.setDeveloperMode(true)
                return (manager, bundle)
            }
        #endif

        @Test func deviceCallsCheckForegroundAndDisclosuresBeforeAccess() {
            let runner = runner(trusted: false)
            for call: ExtensionWire.HostCall in [.sampleColor, .audioOutputs, .setAudioOutput(uid: "missing")]
            {
                guard
                    case .reply(.failure(.foregroundRequired)) = runner.perform(
                        call, from: Self.caller, showsUI: false, permissions: [.audioOutput])
                else { Issue.record("Background device interaction: \(call)"); continue }
            }
            for call: ExtensionWire.HostCall in [
                .audioOutputs, .setAudioOutput(uid: "missing"), .batteryStatus
            ] {
                guard case .reply(.failure(.failure)) = runner.perform(call, from: Self.caller, showsUI: true)
                else { Issue.record("Undisclosed device call: \(call)"); continue }
            }
            guard
                case .asyncReply(keepsVisible: false, _, _) = runner.perform(
                    .batteryStatus, from: Self.caller, showsUI: false, permissions: [.powerTelemetry])
            else { Issue.record("A menu can read battery status"); return }
        }

        @Test func missingAndDeniedAudioOutputsHaveDifferentOutcomes() async {
            let runner = runner(trusted: false)
            guard
                case .asyncReply(_, let cancellation, let operation) = runner.perform(
                    .setAudioOutput(uid: UUID().uuidString), from: Self.caller, showsUI: true,
                    permissions: [.audioOutput])
            else { Issue.record("Expected a device lookup"); return }
            #expect(await operation() == .failure(.deviceUnavailable))
            guard case .failure = cancellation else {
                Issue.record("A cancelled change cannot report success"); return
            }
            #expect(
                ExtensionAudioOutput.failure(AudioHardwareError(kAudioDevicePermissionsError))
                    == .permissionOff)
        }

        @Test func sampledColorsAreRoundedInSRGB() {
            #expect(
                ExtensionColorSampler.hex(NSColor(srgbRed: 0, green: 0.5, blue: 1, alpha: 1)) == "#0080FF")
            let wide = NSColor(displayP3Red: 0.5, green: 0.25, blue: 0.75, alpha: 1)
            #expect(ExtensionColorSampler.hex(wide) == "#893BC6")
        }

        @Test(.timeLimit(.minutes(1)))
        func stoppingASampleReleasesItsProcessAndAllowsAnotherSample() async throws {
            var child: pid_t?
            let sampler = ExtensionColorSampler {
                let link = try ExtensionColorSampler.Link.spawn(
                    URL(filePath: "/bin/sleep"), arguments: ["60"])
                child = link.childProcessIdentifier
                return link
            }
            for _ in 0..<2 {
                child = nil
                let pending = Task.immediate { try await sampler.sample() }
                defer { pending.cancel() }
                let pid = try #require(child)
                await #expect(
                    throws: ExtensionWire.HostCallError.failure(
                        message: "A color sample is already in progress.")
                ) {
                    try await sampler.sample()
                }
                let (exits, exit) = AsyncStream<Void>.makeStream()
                let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
                defer { source.cancel() }
                source.setEventHandler { exit.yield() }
                source.setRegistrationHandler { pending.cancel() }
                source.activate()
                await #expect(throws: CancellationError.self) { try await pending.value }
                var iterator = exits.makeAsyncIterator()
                try #require(await iterator.next() != nil)
            }
        }

        @Test func batteryEstimateUsesTheCurrentPowerState() throws {
            var fields: [String: Any] = [
                kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSCurrentCapacityKey: 20, kIOPSMaxCapacityKey: 80,
                kIOPSIsChargingKey: true, kIOPSPowerSourceStateKey: kIOPSACPowerValue,
                kIOPSTimeToFullChargeKey: 45, kIOPSTimeToEmptyKey: 120
            ]
            #expect(
                try ExtensionPowerSystem.batteryStatus(fields)
                    == .init(
                        percentage: 25, onACPower: true,
                        isCharging: true, minutesRemaining: 45))
            fields[kIOPSIsChargingKey] = false
            #expect(try ExtensionPowerSystem.batteryStatus(fields)?.minutesRemaining == nil)
            fields[kIOPSPowerSourceStateKey] = kIOPSBatteryPowerValue
            #expect(try ExtensionPowerSystem.batteryStatus(fields)?.minutesRemaining == 120)
            fields[kIOPSTimeToEmptyKey] = -1
            #expect(try ExtensionPowerSystem.batteryStatus(fields)?.minutesRemaining == nil)
            fields[kIOPSMaxCapacityKey] = 0
            #expect(throws: ExtensionWire.HostCallError.self) {
                try ExtensionPowerSystem.batteryStatus(fields)
            }
            fields[kIOPSIsPresentKey] = false
            #expect(try ExtensionPowerSystem.batteryStatus(fields) == nil)
            #expect(try ExtensionPowerSystem.batteryStatus([kIOPSTypeKey: kIOPSUPSType]) == nil)
        }

        @Test func remindersAndCaptureCheckGrantsBeforeStartingOperations() throws {
            let calls = runner(trusted: false)
            for call: ExtensionWire.HostCall in [
                .requestReminderAccess, .createReminder(list: "B", title: "Milk", due: nil),
                .completeReminder(list: "B", id: "1"), .recognizeScreenRegion, .recognizeClipboardImage
            ] {
                guard
                    case .reply(.failure(.foregroundRequired)) = calls.perform(
                        call, from: Self.caller, showsUI: false,
                        permissions: [.reminders, .screenCapture, .clipboardRead])
                else { Issue.record("Unexpected background access"); continue }
            }
            for call: ExtensionWire.HostCall in [
                .reminderLists, .reminders(list: "A"), .recognizeScreenRegion, .recognizeClipboardImage
            ] {
                guard case .reply(.failure) = calls.perform(call, from: Self.caller, showsUI: true)
                else { Issue.record("Undeclared capability"); continue }
            }
            for state: EKAuthorizationStatus in [.notDetermined, .restricted, .denied, .writeOnly] {
                #expect(throws: ExtensionWire.HostCallError.permissionOff) {
                    try ExtensionReminders.requireAccess(state)
                }
            }
            try ExtensionReminders.requireAccess(.fullAccess)
            let date = try ExtensionReminders.dateComponents("2026-03-08")
            #expect(
                date.year == 2026 && date.month == 3 && date.day == 8 && date.hour == nil
                    && date.timeZone == nil)
            for invalid in ["2026-02-30", "2026-3-08", "0000-01-01"] {
                #expect(throws: ExtensionWire.HostCallError.self) {
                    try ExtensionReminders.dateComponents(invalid)
                }
            }
        }

        @Test func screenRecognitionDenialAndCancellation() async throws {
            await #expect(throws: ExtensionWire.HostCallError.permissionOff) {
                try await ExtensionImageOperations.recognizeRegion(hasAccess: { false }) { _ in
                    Issue.record("Started capture without permission")
                    return false
                }
            }
            let selection = AsyncStream<URL>.makeStream()
            let result = try await ExtensionImageOperations.recognizeRegion(hasAccess: { true }) { url in
                try Data().write(to: url)
                selection.continuation.yield(url)
                selection.continuation.finish()
                return false
            }
            #expect(result == nil)
            for await url in selection.stream {
                #expect(!FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
            }
        }

        @Test func convertingTransparentPNGPreservesAlpha() async throws {
            let pixel = try #require(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4,
                    bitsPerPixel: 32)
            )
            pixel.setColor(.clear, atX: 0, y: 0)
            let input = try #require(pixel.representation(using: .png, properties: [:]))
            let root = scratch.url
            try input.write(to: root.appending(path: "alpha.png"))
            let name = try await ExtensionImageOperations.convert("alpha.png", in: root, to: .png)
            let output = try Data(contentsOf: root.appending(path: name))
            let decoded = try #require(NSBitmapImageRep(data: output))
            #expect(decoded.colorAt(x: 0, y: 0)?.alphaComponent == 0)
        }

        @Test func qrConversionReadsCurrentBytesAndPreservesItsInput() async throws {
            let root = scratch.url
            let path = try await ExtensionImageOperations.qrCode("Tinycast ✓", in: root)
            let file = root.appending(path: path)
            let original = try Data(contentsOf: file)
            let jpeg = try await ExtensionImageOperations.convert(path, in: root, to: .jpeg)
            let data = try Data(contentsOf: root.appending(path: jpeg))
            #expect(data.prefix(2) == Data([0xFF, 0xD8]))
            #expect(try Data(contentsOf: file) == original)
            try Data("corrupt".utf8).write(to: file, options: .atomic)
            await #expect(throws: ExtensionWire.HostCallError.self) {
                try await ExtensionImageOperations.convert(path, in: root, to: .png)
            }
            await #expect(throws: ExtensionWire.HostCallError.self) {
                try await ExtensionImageOperations.qrCode(String(repeating: "x", count: 2049), in: root)
            }
        }

        @Test func processControlRequiresForegroundAndDisclosure() {
            let runner = runner(trusted: false)
            let call = ExtensionWire.HostCall.processAction(.forceTerminate, targets: [])
            guard
                case .reply(.failure(.foregroundRequired)) = runner.perform(
                    call, from: Self.caller, showsUI: false, permissions: [.processControl])
            else {
                Issue.record("Process control requires a foreground run")
                return
            }
            guard case .reply(.failure(.failure)) = runner.perform(call, from: Self.caller, showsUI: true)
            else {
                Issue.record("Process control requires a manifest disclosure")
                return
            }
            guard
                case .asyncReply = runner.perform(
                    call, from: Self.caller, showsUI: true, permissions: [.processControl])
            else {
                Issue.record("Process control must be cancellable with its run")
                return
            }
        }

        @Test func powerChangesRequireForegroundAndEveryPowerCallRequiresDisclosure() throws {
            let runner = runner(trusted: false)
            let generation = try power.status(for: Self.caller.extensionID).generation
            let assertion = ExtensionWire.PowerAssertion(id: UUID(), reason: "Test", trigger: .manual())
            let foreground: [ExtensionWire.HostCall] = [
                .powerApplications, .setPowerAssertion(assertion, generation: generation),
                .releasePowerAssertion(id: assertion.id, generation: generation)
            ]
            for call in foreground {
                guard
                    case .reply(.failure(.foregroundRequired)) = runner.perform(
                        call, from: Self.caller, showsUI: false, permissions: [.powerAssertions])
                else {
                    Issue.record("A background run cannot list apps or change a power assertion")
                    continue
                }
            }
            for call in foreground + [.powerStatus] {
                guard case .reply(.failure(.failure)) = runner.perform(call, from: Self.caller, showsUI: true)
                else {
                    Issue.record("A power call requires the power-assertions disclosure")
                    continue
                }
            }
            guard
                case .reply(.success(.text(let result))) = runner.perform(
                    .powerStatus, from: Self.caller, showsUI: false, permissions: [.powerAssertions])
            else {
                Issue.record("A background run can read its own assertion status")
                return
            }
            let status = try JSONDecoder().decode(ExtensionWire.PowerStatus.self, from: Data(result.utf8))
            #expect(status.generation == generation)
            #expect(status.assertions.isEmpty)
        }

        @Test func deadlineCallsRequireAForegroundRun() {
            let deadline = ExtensionWire.Deadline(id: UUID(), generation: 1, at: .now + 60)
            let calls: [ExtensionWire.HostCall] = [
                .scheduleDeadline(deadline),
                .cancelDeadline(id: deadline.id, generation: deadline.generation),
                .requestDeadlineNotifications
            ]
            for call in calls {
                #expect(reply(to: call, trusted: false, showsUI: false) == .failure(.foregroundRequired))
            }
            #expect(
                deadlines.date(for: .init(id: deadline.id, generation: 1), of: Self.caller.extensionID) == nil
            )
        }

        @Test func deviceCodeStaysVisibleForTheBrowserAndOnlyEscapeCancels() throws {
            let preferences = try ScratchDefaults("device-code")
            var panel: DialogPanel?
            var visibility: [Bool] = []
            let dialogs = DialogController(
                settings: AppSettings(defaults: preferences.defaults, domain: preferences.name),
                onPresentationChanged: { visibility.append($0) },
                orderPanel: { panel = $0 })
            let url = try #require(URL(string: "https://oauth.example/verify"))
            var opened: [URL] = []
            var cancellations = 0
            func show() throws -> @MainActor () -> Void {
                let dismiss = dialogs.presentDeviceCode(
                    "TEST-ONLY", at: url, open: { opened.append($0) }, onCancel: { cancellations += 1 })
                return try #require(dismiss)
            }
            let dismiss = try show()
            let first = try #require(panel)
            #expect(opened.isEmpty)
            first.onKey?(.confirm)
            dialogs.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: first))
            #expect(opened == [url])
            #expect(visibility == [true])
            first.onKey?(.cancel)
            #expect(cancellations == 1)
            let second = try show()
            dismiss()
            #expect(visibility == [true, false, true])
            second()
            #expect(cancellations == 1)
            #expect(visibility == [true, false, true, false])
        }

        @Test(arguments: [false, true])
        func accountAuthorizationChecksForegroundAndNetworkDisclosure(_ device: Bool) async {
            let account = ExtensionWire.Authorization(
                provider: "fixture", account: "primary", clientID: "desktop-client",
                authorizationEndpoint: URL(string: "https://oauth.example/authorize")!,
                tokenEndpoint: URL(string: "https://oauth.example/token")!,
                usesDeviceCode: device ? true : nil)
            let runner = runner(trusted: false)
            for call in [ExtensionWire.HostCall.authorize(account), .signOut(account)] {
                let result = runner.perform(call, from: Self.caller, showsUI: false, permissions: [.network])
                guard case .reply(.failure(.foregroundRequired)) = result else {
                    Issue.record("A background run cannot change an account grant")
                    continue
                }
            }
            for call in [ExtensionWire.HostCall.authorize(account), .accessToken(account), .signOut(account)]
            {
                let result = runner.perform(call, from: Self.caller, showsUI: true)
                guard case .reply(.failure(.failure)) = result else {
                    Issue.record("An account host call requires a network disclosure")
                    continue
                }
            }
            guard
                case .asyncReply(false, _, let access) = runner.perform(
                    .accessToken(account), from: Self.caller, showsUI: false, permissions: [.network])
            else {
                Issue.record("A background run can read existing credentials without showing UI")
                return
            }
            #expect(await access() == .success(nil))
        }

        @Test func notificationDenialLeavesTheCountdownUsable() async {
            let runner = runner(trusted: false)
            guard
                case .interaction(let request) = runner.perform(
                    .requestDeadlineNotifications, from: Self.caller, showsUI: true,
                    permissions: [.notifications]
                )
            else {
                Issue.record("Expected a notification authorization request")
                return
            }
            let allowed = await withCheckedContinuation { continuation in
                _ = request { continuation.resume(returning: $0) }
            }
            #expect(!allowed)
            let deadline = ExtensionWire.Deadline(id: UUID(), generation: 1, at: .now + 60)
            let countdown = ExtensionUI.MenuBar.Countdown(id: deadline.id, generation: 1)
            #expect(reply(to: .scheduleDeadline(deadline), trusted: false) == .success(nil))
            #expect(deadlines.date(for: countdown, of: Self.caller.extensionID) == deadline.at)
            #expect(
                reply(to: .cancelDeadline(id: deadline.id, generation: 1), trusted: false) == .success(nil))
            #expect(deadlines.date(for: countdown, of: Self.caller.extensionID) == nil)
        }

        @Test func filePickersAndExternalHandoffsRequireForegroundDisclosure() async {
            let runner = runner(trusted: false)
            let calls: [ExtensionWire.HostCall] = [
                .chooseFile(kind: .file, selection: "input"), .finderSelection(selection: "input"),
                .selectFiles(.finder), .selectFiles(.filePicker), .selectFiles(.folderPicker),
                .exportFile(stagedName: "report.txt", name: "report.txt"),
                .fileOperation(.trash, target: .init(selection: "input")),
                .editFiles(
                    .deletePermanently, folder: .init(selection: "source"), names: ["a.txt"], newName: nil),
                .fileOperation(.openWith, target: .init(selection: "input")),
                .openInApplication(bundleID: "com.microsoft.VSCode", target: .file(.init(selection: "input")))
            ]
            for call in calls {
                guard
                    case .reply(.failure(.foregroundRequired)) = runner.perform(
                        call, from: Self.caller, showsUI: false, permissions: [.fileAccess, .openApplications]
                    )
                else { Issue.record("Background request reached a foreground file action"); continue }
                guard case .reply(.failure(.failure)) = runner.perform(call, from: Self.caller, showsUI: true)
                else { Issue.record("File action bypassed its manifest disclosure"); continue }
            }
            for call: ExtensionWire.HostCall in [.finderSelection(selection: "input"), .selectFiles(.finder)]
            {
                guard
                    case .asyncReply(true, _, let readFinder) = runner.perform(
                        call, from: Self.caller, showsUI: true, permissions: [.fileAccess])
                else { Issue.record("Expected a Finder request"); continue }
                #expect(await readFinder() == .failure(.fileAccessDenied))
            }
        }

        @Test func openWithNeedsBothDisclosuresAndKeepsTheRunVisible() async {
            let call = ExtensionWire.HostCall.fileOperation(.openWith, target: .init(selection: "input"))
            for permission in [ExtensionPermission.fileAccess, .openApplications] {
                guard case .failure(.failure) = reply(to: call, trusted: false, permissions: [permission])
                else {
                    Issue.record("One disclosure was sufficient to open a file in another app")
                    continue
                }
            }
            let outcome = runner(trusted: false).perform(
                call, from: Self.caller, showsUI: true, permissions: [.fileAccess, .openApplications])
            guard case .asyncReply(true, _, let open) = outcome else {
                Issue.record("Expected a foreground file chooser")
                return
            }
            #expect(await open() == .failure(.fileUnavailable))
        }

        @Test func automationRequiresTheDisclosedBundleAndForegroundConsent() async throws {
            let bundleID = "com.example.companion"
            let check = ExtensionWire.HostCall.automationTarget(bundleID: bundleID, requestPermission: false)
            let request = ExtensionWire.HostCall.automationTarget(bundleID: bundleID, requestPermission: true)
            let target = ExtensionWire.AutomationTarget(
                bundleID: bundleID, processIdentifier: 42, version: "1.2")
            var runner = runner(trusted: false)
            var consentRequests: [Bool] = []
            runner.automationTarget = { requestedBundleID, requestPermission in
                #expect(requestedBundleID == bundleID)
                consentRequests.append(requestPermission)
                return target
            }
            guard
                case .reply(.failure(.failure)) = runner.perform(
                    check, from: Self.caller, showsUI: true, automationTargets: ["com.example.other"]),
                case .reply(.failure(.foregroundRequired)) = runner.perform(
                    request, from: Self.caller, showsUI: false, automationTargets: [bundleID]),
                case .asyncReply(false, _, let lookup) = runner.perform(
                    check, from: Self.caller, showsUI: false, automationTargets: [bundleID]),
                case .asyncReply(true, _, let authorize) = runner.perform(
                    request, from: Self.caller, showsUI: true, automationTargets: [bundleID])
            else {
                Issue.record("Automation access must be scoped to its disclosure and consent")
                return
            }
            #expect(consentRequests.isEmpty)
            for operation in [lookup, authorize] {
                guard case .success(.text(let text)) = await operation() else {
                    Issue.record("Expected a typed Automation target")
                    return
                }
                #expect(
                    try JSONDecoder().decode(ExtensionWire.AutomationTarget.self, from: Data(text.utf8))
                        == target
                )
            }
            #expect(consentRequests == [false, true])
        }

        @Test func automationSurfacesADeclinedGrant() async {
            let bundleID = "com.example.companion"
            var runner = runner(trusted: false)
            runner.automationTarget = { _, _ in throw ExtensionWire.HostCallError.permissionOff }
            guard
                case .asyncReply(true, _, let request) = runner.perform(
                    .automationTarget(bundleID: bundleID, requestPermission: true), from: Self.caller,
                    showsUI: true, automationTargets: [bundleID])
            else { Issue.record("Expected a foreground permission request"); return }
            #expect(await request() == .failure(.permissionOff))
        }

        @Test func automationRejectsTinycastAsACompanion() async throws {
            let identifier = "com.example.host"
            for bundleID in [identifier, identifier.uppercased()] {
                await #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
                    try await ExtensionAutomationAccess.target(
                        bundleID, requestPermission: false, hostBundleID: identifier)
                }
            }
        }

        @Test func automationFindsAMissingProcessAndHonorsCancellation() async {
            await #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
                try await ExtensionAutomationAccess.checkPermission(to: .max, requestPermission: false)
            }
            let request = Task {
                try await ExtensionAutomationAccess.checkPermission(to: .max, requestPermission: true)
            }
            request.cancel()
            await #expect(throws: CancellationError.self) { try await request.value }
        }

        @Test(.timeLimit(.minutes(1)))
        func aForegroundCopyOwnsTheStagedFileAndPNG() async throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let cache = scratch.url.appending(path: "clipboard", directoryHint: .isDirectory)
            let alias = scratch.url.appending(path: "clipboard-alias", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: cache)
            let waits = ControlledWaits()
            let clipboard = ExtensionClipboard(pasteboard: board, directory: alias, wait: waits.suspend)
            var runner = runner(trusted: false)
            runner.clipboard = clipboard
            let stagedFile = scratch.url.appending(path: "original.gif")
            let stagedPNG = scratch.url.appending(path: "code.png")
            let png = try #require(
                Data(
                    base64Encoded:
                        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
                ))
            let original = Data("original".utf8)
            try original.write(to: stagedFile)
            try png.write(to: stagedPNG)

            func copy(_ call: ExtensionWire.HostCall) async throws {
                guard
                    case .reply(.failure(.foregroundRequired)) = runner.perform(
                        call, from: Self.caller, showsUI: false, dataFolder: scratch.url)
                else { Issue.record("The copy should require foreground"); return }
                guard
                    case .asyncReply(false, _, let perform) = runner.perform(
                        call, from: Self.caller, showsUI: true, dataFolder: scratch.url)
                else { Issue.record("Expected an asynchronous clipboard copy"); return }
                try #require(await perform() == .success(nil))
            }

            try await copy(.copyFile(stagedName: "original.gif"))
            let published = try #require(PasteboardFiles.urls(on: board).first)
            #expect(published.lastPathComponent == stagedFile.lastPathComponent)
            #expect(published != stagedFile)
            try FileManager.default.removeItem(at: stagedFile)
            #expect(try Data(contentsOf: published) == original)

            let initial = try await waits.next()
            PasteboardFiles.write(published.resolvingSymlinksInPath(), to: board)
            let retired = cache.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: retired, withIntermediateDirectories: false)
            initial.release()
            let changed = try await waits.next()
            #expect(FileManager.default.fileExists(atPath: retired.path))
            changed.release()
            let stable = try await waits.next()
            #expect(!FileManager.default.fileExists(atPath: retired.path))
            #expect(try Data(contentsOf: published) == original)

            try await copy(.copyPNG(stagedName: "code.png"))
            try FileManager.default.removeItem(at: stagedPNG)
            #expect(board.data(forType: .png) == png)
            #expect(NSImage(pasteboard: board)?.size == NSSize(width: 1, height: 1))
            stable.release()
            let pendingSweep = try await waits.next()
            #expect(FileManager.default.fileExists(atPath: published.path))
            pendingSweep.release()
            for await _ in try directoryChanges(at: cache)
            where !FileManager.default.fileExists(atPath: published.path) {
                break
            }
            #expect(!FileManager.default.fileExists(atPath: published.path))
        }

        private func pasteRunner(
            _ board: NSPasteboard, action: UUID, write: ((NSPasteboardItem) -> Bool)? = nil
        ) -> ExtensionHostCallRunner {
            var calls = runner(trusted: true)
            calls.clipboard = ExtensionClipboard(
                pasteboard: board, directory: scratch.url.appending(path: "snapshots"), writeItem: write)
            calls.filePasteTarget = { $0 == Self.caller && $1 == action ? Fixture.hostApplication : nil }
            calls.postPaste = { [effects] pid in
                effects.filePastes.append(pid)
                return true
            }
            return calls
        }

        private func pasteResult(
            _ call: ExtensionWire.HostCall, using calls: ExtensionHostCallRunner,
            permissions: [ExtensionPermission] = [.paste], foreground: Bool = true
        ) async -> ExtensionHostCallRunner.Reply {
            switch calls.perform(
                call, from: Self.caller, showsUI: foreground, permissions: permissions,
                dataFolder: scratch.url)
            {
            case .reply(let reply): return reply
            case .asyncReply(_, _, let perform): return await perform()
            case .interaction:
                Issue.record("Unexpected paste interaction")
                return .failure(.foregroundRequired)
            }
        }

        @Test(arguments: [true, false])
        func filePastePublishesTheOriginalBytesForOneTarget(selected: Bool) async throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let action = UUID()
            let calls = pasteRunner(board, action: action)
            let name = selected ? "Café.dat" : "original.gif"
            let bytes = Data([0x47, 0x49, 0x46, 0, 255])
            let file = scratch.url.appending(path: name)
            try bytes.write(to: file)
            let call: ExtensionWire.HostCall
            if selected {
                let folder = try await ExtensionFileBookmark.create(for: scratch.url, kind: .folder)
                try installed.saveSelectedFile(folder, named: "input", for: Self.caller.extensionID)
                call = .pasteSelectedFile(.init(selection: "input", relativePath: name), action: action)
            } else {
                call = .pasteFile(stagedName: name, byteCount: bytes.count, action: action)
            }
            let permissions: [ExtensionPermission] = selected ? [.paste, .fileAccess] : [.paste]
            try #require(await pasteResult(call, using: calls, permissions: permissions) == .success(nil))
            #expect(effects.filePastes == [getpid()])
            let snapshot = try #require(PasteboardFiles.urls(on: board).first)
            #expect(snapshot.lastPathComponent == name)
            #expect(board.data(forType: ClipboardManager.internalType) != nil)
            try FileManager.default.removeItem(at: file)
            #expect(try Data(contentsOf: snapshot) == bytes)
        }

        @Test func filePasteRequiresAnActiveDestinationAndDeclaredGrants() async throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let action = UUID()
            var calls = pasteRunner(board, action: action)
            let change = board.changeCount
            let staged = ExtensionWire.HostCall.pasteFile(stagedName: "a", byteCount: 1, action: action)
            let selected = ExtensionWire.HostCall.pasteSelectedFile(.init(selection: "a"), action: action)
            for call in [staged, selected] {
                #expect(
                    await pasteResult(call, using: calls, foreground: false) == .failure(.foregroundRequired))
                guard
                    case .failure(.failure) = await pasteResult(
                        call, using: calls, permissions: [.fileAccess])
                else { Issue.record("Missing paste disclosure was accepted"); return }
            }
            guard case .failure(.failure) = await pasteResult(selected, using: calls) else {
                Issue.record("Missing file access disclosure was accepted")
                return
            }
            calls.canPaste = { _ in false }
            #expect(await pasteResult(staged, using: calls) == .failure(.permissionOff))
            calls.canPaste = { $0 == .current }
            calls.filePasteTarget = { _, _ in nil }
            #expect(await pasteResult(staged, using: calls) == .failure(.applicationUnavailable))
            #expect(board.changeCount == change)
            #expect(effects.filePastes.isEmpty)
        }

        @Test func filePasteRefusesMissingEscapedUnfinishedAndOversizeFiles() async throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let action = UUID()
            let calls = pasteRunner(board, action: action)
            let change = board.changeCount
            let short = scratch.url.appending(path: "short")
            try Data([1]).write(to: short)
            try Data().write(to: scratch.url.appending(path: "empty"))
            try FileManager.default.createSymbolicLink(
                at: scratch.url.appending(path: "link"), withDestinationURL: short)
            let large = scratch.url.appending(path: "large")
            let size = (16 << 20) + 1
            try Data().write(to: large)
            let handle = try FileHandle(forWritingTo: large)
            try handle.truncate(atOffset: UInt64(size))
            try handle.close()
            for (name, count) in [
                ("missing", 1), ("../short", 1), ("link", 1), ("short", 2), ("empty", 0), ("large", size)
            ] {
                let call = ExtensionWire.HostCall.pasteFile(
                    stagedName: name, byteCount: count, action: action)
                guard case .failure = await pasteResult(call, using: calls) else {
                    Issue.record("Accepted \(name)")
                    continue
                }
            }
            #expect(board.changeCount == change)
            #expect(effects.filePastes.isEmpty)
        }

        @Test func aReplacedSelectionNeverReachesThePasteboard() async throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let action = UUID()
            let calls = pasteRunner(board, action: action)
            let file = scratch.url.appending(path: "sample.dat")
            try Data([1]).write(to: file)
            let bookmark = try await ExtensionFileBookmark.create(for: file, kind: .file)
            try installed.saveSelectedFile(bookmark, named: "input", for: Self.caller.extensionID)
            try Data([2]).write(to: file, options: .atomic)
            let call = ExtensionWire.HostCall.pasteSelectedFile(.init(selection: "input"), action: action)
            let change = board.changeCount
            #expect(
                await pasteResult(call, using: calls, permissions: [.paste, .fileAccess])
                    == .failure(.fileUnavailable))
            #expect(board.changeCount == change)
            #expect(effects.filePastes.isEmpty)
        }

        enum PasteFailure: CaseIterable { case write, clipboard, destination, permission }

        @Test(arguments: PasteFailure.allCases)
        func aFailedOrSupersededWriteNeverSendsPaste(_ failure: PasteFailure) async throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let action = UUID()
            var available = true
            var trusted = true
            var attempted = false
            var calls = pasteRunner(board, action: action) { item in
                attempted = true
                if failure == .write { return false }
                let written = board.writeObjects([item])
                if failure == .clipboard { _ = Paster.copyPlainText("superseded", to: board) }
                if failure == .destination { available = false }
                if failure == .permission { trusted = false }
                return written
            }
            calls.filePasteTarget = { _, _ in available ? Fixture.hostApplication : nil }
            calls.canPaste = { $0 == .current && trusted }
            try Data([1]).write(to: scratch.url.appending(path: "file"))
            let call = ExtensionWire.HostCall.pasteFile(stagedName: "file", byteCount: 1, action: action)
            let result = await pasteResult(call, using: calls)
            if failure == .permission { #expect(result == .failure(.permissionOff)) }
            guard case .failure = result else {
                Issue.record("Expected a failed handoff")
                return
            }
            #expect(attempted)
            if failure == .write {
                let folder = scratch.url.appending(path: "snapshots")
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
            }
            #expect(effects.filePastes.isEmpty)
        }

        @Test func anUnavailablePasteEventFailsTheHandoff() async throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let action = UUID()
            var calls = pasteRunner(board, action: action)
            var attempts = 0
            calls.postPaste = { _ in
                attempts += 1
                return false
            }
            try Data([1]).write(to: scratch.url.appending(path: "file"))
            let call = ExtensionWire.HostCall.pasteFile(stagedName: "file", byteCount: 1, action: action)
            #expect(await pasteResult(call, using: calls) == .failure(.applicationUnavailable))
            #expect(attempts == 1)
        }

        @Test func notificationCallsRequireManifestDisclosure() {
            let deadline = ExtensionWire.Deadline(
                id: UUID(), generation: 1, at: .now + 60, notification: "Done")
            let calls: [ExtensionWire.HostCall] = [.requestDeadlineNotifications, .scheduleDeadline(deadline)]
            for call in calls {
                guard case .failure(.failure)? = reply(to: call, trusted: false) else {
                    Issue.record("Expected a failure for an undeclared notification call")
                    continue
                }
            }
            #expect(
                deadlines.date(for: .init(id: deadline.id, generation: 1), of: Self.caller.extensionID) == nil
            )
        }

        @Test(arguments: [false, true])
        func clipboardTextRequiresDisclosure(_ showsUI: Bool) throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            try #require(board.setString("Fixture text", forType: .string))
            var calls = runner(trusted: false)
            calls.clipboard = ExtensionClipboard(pasteboard: board, directory: scratch.url)

            let undeclared = calls.perform(.readClipboard, from: Self.caller, showsUI: showsUI)
            guard case .reply(.failure(.failure)) = undeclared else {
                Issue.record("An undeclared clipboard read reached the pasteboard")
                return
            }
            let declared = calls.perform(
                .readClipboard, from: Self.caller, showsUI: showsUI, permissions: [.clipboardRead])
            guard case .reply(let result) = declared else {
                Issue.record("Clipboard text should reply immediately")
                return
            }
            #expect(result == .success(.text("Fixture text")))
        }

        @Test(arguments: [ExtensionWire.HostCall.paste(text: "hi"), .selectedText])
        func accessibilityEffectsRequireTheirDisclosure(_ call: ExtensionWire.HostCall) {
            for trusted in [false, true] {
                let result = reply(
                    to: call, trusted: trusted, permissions: [.clipboardRead], selection: "text")
                guard case .failure(.failure)? = result else {
                    Issue.record("Expected a manifest disclosure failure for \(call)")
                    continue
                }
            }
            #expect(effects.pasted.isEmpty)
            #expect(effects.selectionReads == 0)
        }

        @Test(arguments: [
            (ExtensionWire.HostCall.paste(text: "hi"), ExtensionPermission.paste),
            (.selectedText, .accessibility)
        ])
        func aCallWhosePermissionIsOffSaysSoAndDoesNothing(
            _ call: ExtensionWire.HostCall, _ permission: ExtensionPermission
        ) {
            let result = reply(to: call, trusted: false, permissions: [permission], selection: "text")
            #expect(result == .failure(.permissionOff))
            #expect(effects.pasted.isEmpty)
            #expect(effects.selectionReads == 0)
        }

        @Test(
            .enabled(if: HelloBundle.isAvailable, HelloBundle.requirement), .timeLimit(.minutes(1)),
            arguments: ["selected-text", "paste-greeting"], [false, true])
        func packedCommandsRespectTheTargetGrant(_ command: String, allowed: Bool) async throws {
            let bundle = try ExtensionBundle.load(at: HelloBundle.url(), origin: .store)
            let id = ExtensionCommandID(extensionID: bundle.id, command: command)
            let calls = runner(trusted: allowed, selection: "Sample selection")
            let start = ExtensionWire.Start(
                api: .current, command: command, reason: .user, preferences: ["name": .text("Ada")],
                dataFolder: scratch.url, locale: "en-US", appearance: .dark)
            let run = ExtensionSession(
                extensionID: bundle.id, executable: bundle.executableURL, start: start
            ) { call in
                calls.perform(call, from: id, showsUI: true, permissions: bundle.manifest.permissions)
            }
            try run.launch()
            defer { run.stop(.closed) }
            for await ready in Observations({
                if case .detail(let detail) = run.ui, !detail.isLoading { return true }
                return run.state == .gone
            }) where ready { break }

            if !allowed {
                guard case .detail(let detail) = run.ui else {
                    Issue.record("Expected a permission request")
                    return
                }
                #expect(detail.actions.first?.id == "open-permission-settings")
                #expect(effects.selectionReads == 0)
                #expect(effects.pasted.isEmpty)
            } else if command == "selected-text" {
                guard case .detail(let detail) = run.ui else {
                    Issue.record("Expected the selection")
                    return
                }
                #expect(detail.markdown.contains("Sample selection"))
                #expect(effects.selectionReads == 1)
            } else {
                #expect(effects.pasted == ["Hello, Ada."])
            }
            run.stop(.closed)
            for await state in Observations({ run.state }) where state == .gone { break }
            #expect(run.state == .gone)
        }

        @Test func aMissingPasteTargetNeverChangesTheClipboard() async {
            var calls = runner(trusted: true)
            calls.pasteTarget = { nil }
            #expect(await pasteResult(.paste(text: "hi"), using: calls) == .failure(.applicationUnavailable))
            #expect(effects.pasted.isEmpty)
        }

        @Test func selectionRefusalSurvivesAValidAppGrant() async {
            var calls = runner(trusted: true)
            for refusal in [AccessibilityText.Selection.secure, .denied] {
                calls.selectedText = { refusal }
                let result = await pasteResult(.selectedText, using: calls, permissions: [.accessibility])
                #expect(result == .failure(.permissionOff))
            }
        }

        @Test func theSameCallWorksOnceThePermissionIsOn() {
            let call = ExtensionWire.HostCall.paste(text: "hi")
            #expect(
                reply(to: call, trusted: false, permissions: [.paste]) == .failure(.permissionOff)
            )
            #expect(reply(to: call, trusted: true, permissions: [.paste]) == .success(nil))
            #expect(effects.pasted == ["hi"])
        }

        @Test(arguments: ["text", nil], [false, true])
        func selectedTextRepliesWithTheSelection(_ selection: String?, _ showsUI: Bool) {
            let result = reply(
                to: .selectedText, trusted: true, showsUI: showsUI, permissions: [.accessibility],
                selection: selection)
            #expect(result == .success(selection.map(ExtensionWire.Value.text)))
        }

        @Test func aRunTheUserDidNotStartNeverPastes() {
            let result = reply(to: .paste(text: "hi"), trusted: true, showsUI: false, permissions: [.paste])
            guard case .failure(.failure)? = result else {
                Issue.record("Expected a failure, got \(result)")
                return
            }
            #expect(effects.pasted.isEmpty)
        }

        @Test func permissionSettingsOpenWithoutThePermission() {
            #expect(
                reply(to: .openPermissionSettings, trusted: false)
                    == .success(nil))
            #expect(effects.permissionSettingsOpened == 1)
        }

        @Test func settingsOpenOnTheCallersPage() {
            #expect(
                reply(to: .openSettings, trusted: false) == .success(nil))
            #expect(effects.settingsOpened == ["hello"])
        }

        @Test(arguments: [true, false])
        func aLaunchNamesACommandOfTheCallersExtension(_ background: Bool) {
            let arguments = ["query": "C++ & café", "mode": "Exact"]
            let call = ExtensionWire.HostCall.launch(
                command: "clock", arguments: arguments, context: "{}", inBackground: background)
            #expect(reply(to: call, trusted: false, showsUI: !background) == .success(nil))
            #expect(
                effects.launches.map(\.command) == [
                    ExtensionCommandID(extensionID: "hello", command: "clock")
                ])
            #expect(effects.launches.map(\.arguments) == [arguments])
            #expect(effects.launches.map(\.context) == ["{}"])
            #expect(effects.launches.map(\.inBackground) == [background])
        }

        @Test func aRunTheUserDidNotStartLaunchesOnlyInTheBackground() {
            let call = ExtensionWire.HostCall.launch(command: "greet", context: nil, inBackground: false)
            let result = reply(to: call, trusted: false, showsUI: false)
            guard case .failure(.failure)? = result else {
                Issue.record("Expected a failure, got \(result)")
                return
            }
            #expect(effects.launches.isEmpty)
        }

        @Test func aLaunchThatCannotRunFails() {
            let call = ExtensionWire.HostCall.launch(command: "missing", context: nil, inBackground: true)
            let result = reply(to: call, trusted: false, launches: false)
            guard case .failure(.failure)? = result else {
                Issue.record("Expected a failure, got \(result)")
                return
            }
        }

        @Test(arguments: ["Runs: 3", nil])
        func aSubtitleIsTheCallersOwn(_ subtitle: String?) {
            let result = reply(to: .setSubtitle(subtitle), trusted: false, showsUI: false)
            #expect(result == .success(nil))
            #expect(effects.subtitles == [Self.caller: subtitle])
        }

        @Test(arguments: [nil, "clock"] as [String?])
        func invalidationTargetsTheCallersOwnExtension(_ name: String?) {
            let result = reply(to: .invalidateMenuBar(command: name), trusted: false, showsUI: false)
            #expect(
                effects.invalidated == [
                    .init(extensionID: Self.caller.extensionID, command: name ?? Self.caller.command)
                ])
            if name == "clock" {
                #expect(result == .success(nil))
            } else {
                #expect(result == .failure(.failure(message: "log-run has no menu bar snapshot.")))
            }
        }

        @Test func showingAHUDStillRepliesImmediately() {
            #expect(reply(to: .showHUD("Copied"), trusted: false) == .success(nil))
            #expect(effects.messages == ["Copied"])
        }

        @Test func confirmationIsDeniedInTheBackground() {
            let call = ExtensionWire.HostCall.confirm(
                title: "Reset?", message: "Reset the counter.", destructiveLabel: "Reset")
            #expect(reply(to: call, trusted: false, showsUI: false) == .failure(.foregroundRequired))
        }

        @Test(arguments: [kVK_Escape, kVK_Return])
        func openWithAcceptsOrCancelsTheKeyboardChoice(_ keyCode: Int) async throws {
            let preferences = try ScratchDefaults("open-with")
            let keys = try [kVK_DownArrow, keyCode].map { key in
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: 0, context: nil, characters: "",
                        charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(key)))
            }
            let dialogs = DialogController(
                settings: AppSettings(defaults: preferences.defaults, domain: preferences.name),
                onPresentationChanged: { _ in },
                orderPanel: { panel in
                    for event in keys { panel.sendEvent(event) }
                    #expect(panel.onKey == nil)
                })
            let choice = await dialogs.chooseApplication(
                for: scratch.url.appending(path: "Report.txt"), names: ["Viewer", "Editor"], defaultIndex: 0)
            #expect(choice == (keyCode == kVK_Escape ? nil : 1))
        }

        @Test(arguments: [kVK_Escape, kVK_Return])
        func confirmationUsesTheNativeCancelPath(_ keyCode: Int) throws {
            let preferences = try ScratchDefaults("extension-dialog")
            var panel: DialogPanel?
            var visibility: [Bool] = []
            let dialogs = DialogController(
                settings: AppSettings(defaults: preferences.defaults, domain: preferences.name),
                onPresentationChanged: { visibility.append($0) },
                orderPanel: { panel = $0 })
            let runner = runner(trusted: false, presentConfirmation: dialogs.presentDestructiveConfirmation)
            let call = ExtensionWire.HostCall.confirm(
                title: "Reset?", message: "Reset the counter.", destructiveLabel: "Reset")
            guard case .interaction(let present) = runner.perform(call, from: Self.caller, showsUI: true)
            else {
                Issue.record("Expected a confirmation")
                return
            }

            var choices: [Bool] = []
            let firstDismiss = try #require(present { choices.append($0) })
            #expect(present { _ in Issue.record("The dialog was already busy") } == nil)
            let first = try #require(panel)
            let oldKeyHandler = first.onKey
            let characters = keyCode == kVK_Escape ? "\u{1B}" : "\r"
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: 0, windowNumber: first.windowNumber, context: nil,
                    characters: characters, charactersIgnoringModifiers: characters,
                    isARepeat: false, keyCode: UInt16(keyCode)))
            first.sendEvent(event)
            #expect(choices == [false])
            #expect(first.onKey == nil)

            let secondDismiss = try #require(present { choices.append($0) })
            oldKeyHandler?(.cancel)
            firstDismiss()
            #expect(choices == [false])
            #expect(visibility == [true, false, true])
            secondDismiss()
            #expect(choices == [false, false])
            #expect(visibility == [true, false, true, false])
        }

        private func reply(
            to call: ExtensionWire.HostCall, trusted: Bool, showsUI: Bool = true,
            permissions: [ExtensionPermission] = [], selection: String? = nil, launches: Bool = true
        ) -> ExtensionHostCallRunner.Reply? {
            let outcome = runner(trusted: trusted, selection: selection, launches: launches)
                .perform(call, from: Self.caller, showsUI: showsUI, permissions: permissions)
            guard case .reply(let result) = outcome else {
                Issue.record("Expected an immediate reply for \(call)")
                return nil
            }
            return result
        }
    }
}
