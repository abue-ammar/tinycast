import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Tinycast

extension DictationSuite {
    @MainActor
    @Suite("Field", .timeLimit(.minutes(1)))
    struct DictationFieldTests {
        @Test(arguments: [DictationMode.toggle, .pushToTalk])
        func fieldMicInsertsEvenWithCopyOnlyDestination(_ mode: DictationMode) async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            recording.settings.dictationMode = mode
            let editor = ComposerTextView()

            try await recording.start(editor)
            #expect(recording.coordinator.field?.editor == ObjectIdentifier(editor))
            recording.coordinator.toggle(into: editor)
            try await recording.finishTranscript("Spoken words")

            #expect(editor.string == "Spoken words")
            #expect(recording.output.copies.isEmpty)
            #expect(recording.coordinator.field == nil)
        }

        @Test func onlyTheOwningEditorCanCancelStartingOrActiveCapture() async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            let editor = ComposerTextView()

            recording.coordinator.toggle(into: editor)
            recording.coordinator.cancel(in: editor)
            await recording.coordinator.stopTask?.value

            #expect(recording.capture.stopCount > 0)
            #expect(recording.coordinator.field == nil)
            #expect(!recording.capture.isRecording)

            try await recording.start(editor)
            recording.coordinator.cancel(in: ComposerTextView())
            #expect(recording.capture.isRecording)
            #expect(recording.coordinator.field?.editor == ObjectIdentifier(editor))

            recording.coordinator.cancel(in: editor)
            await recording.coordinator.stopTask?.value
            #expect(!recording.capture.isRecording)
        }

        @Test func switchingChatsDiscardsALateTranscriptInTheReusedEditor() async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            let first = Draft("First draft")
            let second = Draft("Second draft")
            let surface = ComposerWindow(draft: first, coordinator: recording.coordinator)
            defer { surface.close() }
            let editor = try #require(surface.editor)

            try await recording.start(editor)
            recording.coordinator.accept()
            let request = try await recording.nextTranscript()
            surface.show(second)

            #expect(surface.editor === editor)
            #expect(editor.string == "Second draft")
            #expect(recording.coordinator.field == nil)
            request.finish("Late speech for the first chat")
            await recording.coordinator.stopTask?.value
            await recording.queue.drain()
            #expect(first.text == "First draft")
            #expect(second.text == "Second draft")
            #expect(recording.output.messages.isEmpty)
        }

        @Test func closingDisablesTheOldEditorAndReopeningCanRecord() async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            let draft = Draft("First draft")
            let surface = ComposerWindow(draft: draft, coordinator: recording.coordinator)
            let oldEditor = try #require(surface.editor)

            try await recording.start(oldEditor)
            surface.close()
            await recording.coordinator.stopTask?.value

            #expect(recording.coordinator.field == nil)
            #expect(!recording.capture.isRecording)
            #expect(!oldEditor.isEditable)
            #expect(oldEditor.delegate == nil)
            #expect(oldEditor.onDropFiles == nil)

            let reopened = ComposerWindow(draft: draft, coordinator: recording.coordinator)
            defer { reopened.close() }
            let editor = try #require(reopened.editor)
            #expect(editor !== oldEditor)
            try await recording.start(editor)
            #expect(recording.capture.isRecording)
            recording.coordinator.cancel(in: editor)
            await recording.coordinator.stopTask?.value
            #expect(!recording.capture.isRecording)
        }

        enum ComposerChange: Sendable { case switchChat, closeWindow }

        @Test(arguments: [ComposerChange.switchChat, .closeWindow])
        func discardingTheComposerInvalidatesAlreadyQueuedSpeech(_ change: ComposerChange) async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            let first = Draft("First draft")
            let second = Draft("New chat")
            let surface = ComposerWindow(draft: first, coordinator: recording.coordinator)
            defer { surface.close() }
            let editor = try #require(surface.editor)
            let gate = recording.holdDeliveries()
            defer { gate.finish() }

            try await recording.start(editor)
            recording.coordinator.accept()
            let transcription = try #require(recording.coordinator.transcriptionTask)
            try await recording.nextTranscript().finish("Already transcribed")
            await transcription.value

            #expect(!recording.panel.isVisible)
            #expect(recording.coordinator.field?.isTranscribing == true)

            switch change {
            case .switchChat:
                surface.show(second)
                #expect(surface.editor?.string == "New chat")
            case .closeWindow:
                surface.close()
            }

            #expect(recording.coordinator.field == nil)
            gate.finish()
            await recording.coordinator.stopTask?.value
            await recording.queue.drain()
            #expect(first.text == "First draft")
            #expect(second.text == "New chat")
            #expect(recording.output.messages.isEmpty)
        }

        @Test func aFailedLivePasteReportsOnceAtFinish() async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            recording.settings.dictationDestination = .paste
            recording.settings.dictationLiveInsertion = true
            recording.capture.stageLiveChunk()
            var waits = recording.clock.waits.makeAsyncIterator()

            recording.coordinator.pressed()
            let start = try #require(recording.coordinator.startTask)
            await start.value
            #expect(recording.capture.isRecording)
            let poll = try #require(await waits.next())
            #expect(poll.duration == .seconds(2))
            poll.release()
            try await recording.nextTranscript().finish("Spoken words")
            _ = try #require(await waits.next())

            #expect(recording.output.messages.isEmpty)
            recording.coordinator.accept()
            let finish = try #require(recording.coordinator.transcriptionTask)
            await finish.value

            #expect(recording.output.messages == ["Couldn't paste some dictation into this app"])
            #expect(recording.output.copies.isEmpty)
        }

        enum FinishAction: Sendable { case accept, cancel }

        @Test(arguments: [FinishAction.accept, .cancel])
        func finishingKeepsQueuedLiveSpeechAndCancelingDiscardsIt(_ action: FinishAction) async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            recording.settings.dictationLiveInsertion = true
            let editor = ComposerTextView()
            let gate = recording.holdDeliveries()
            defer { gate.finish() }
            var waits = recording.clock.waits.makeAsyncIterator()

            try await recording.start(editor)
            recording.capture.stageLiveChunk()
            let poll = try #require(await waits.next())
            poll.release()
            try await recording.nextTranscript().finish("Spoken words")
            _ = try #require(await waits.next())

            switch action {
            case .accept:
                recording.coordinator.toggle(into: editor)
                let finish = try #require(recording.coordinator.transcriptionTask)
                gate.finish()
                await finish.value
                #expect(recording.coordinator.field == nil)
                #expect(editor.string == "Spoken words")
            case .cancel:
                recording.coordinator.cancel(in: editor)
                gate.finish()
                await recording.coordinator.stopTask?.value
                await recording.queue.drain()
                #expect(!recording.capture.isRecording)

                recording.settings.dictationLiveInsertion = false
                try await recording.start(editor)
                recording.coordinator.toggle(into: editor)
                try await recording.finishTranscript("More words")
                #expect(recording.coordinator.field == nil)
                #expect(editor.string == "More words")
            }
            #expect(recording.output.messages.isEmpty)
        }

        @Test func mutedCuesDuckImmediatelyAndPlayNeitherSound() async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            recording.settings.dictationPlaysSounds = false
            let editor = ComposerTextView()

            recording.coordinator.toggle(into: editor)
            #expect(recording.output.audio == [.duck])
            let start = try #require(recording.coordinator.startTask)
            await start.value
            #expect(recording.capture.isRecording)
            recording.coordinator.toggle(into: editor)
            try await recording.finishTranscript("Spoken words")

            #expect(recording.coordinator.field == nil)
            #expect(!recording.output.audio.contains(.startCue))
            #expect(!recording.output.audio.contains(.stopCue))
        }

        @Test func cuesTrackFirstSamplesAndStopBeforeTheMicrophoneCloses() async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            let editor = ComposerTextView()

            try await recording.start(editor)
            #expect(recording.output.audio.isEmpty)
            recording.capture.onLevels?([])
            let cue = try #require(recording.coordinator.cueTask)
            await cue.value
            #expect(recording.output.audio == [.startCue, .duck])

            recording.coordinator.toggle(into: editor)
            #expect(recording.output.audio == [.startCue, .duck, .restore, .stopCue])
            #expect(recording.capture.isRecording)
            try await recording.finishTranscript("Spoken words")
            #expect(recording.coordinator.field == nil)
            #expect(editor.string == "Spoken words")
        }

        @Test func cancelingAfterTheStartCueDoesNotPlayAStopCue() async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            let editor = ComposerTextView()
            try await recording.start(editor)
            recording.capture.onLevels?([])
            let cue = try #require(recording.coordinator.cueTask)
            await cue.value
            try #require(recording.output.audio.contains(.duck))

            recording.coordinator.cancel(in: editor)
            await recording.coordinator.stopTask?.value

            #expect(!recording.capture.isRecording)
            #expect(!recording.output.audio.contains(.stopCue))
        }

        @Test(arguments: [false, true])
        func bluetoothCueWaitsHalfASecondAndIsSuppressedByCancellation(_ cancel: Bool) async throws {
            let recording = try Recording()
            defer { recording.shutdown() }
            let editor = ComposerTextView()
            try await recording.start(editor)
            recording.capture.isBluetooth = true
            var waits = recording.clock.waits.makeAsyncIterator()

            recording.capture.onLevels?([])
            let cue = try #require(recording.coordinator.cueTask)
            let settle = try #require(await waits.next())
            defer { settle.release() }
            #expect(settle.duration == .milliseconds(500))
            #expect(recording.output.audio.isEmpty)

            if cancel { recording.coordinator.cancel(in: editor) }
            settle.release()
            await cue.value

            if cancel {
                await recording.coordinator.stopTask?.value
                #expect(!recording.output.audio.contains(.startCue))
                #expect(!recording.output.audio.contains(.duck))
            } else {
                #expect(recording.output.audio == [.startCue, .duck])
                recording.coordinator.cancel(in: editor)
                await recording.coordinator.stopTask?.value
            }
        }

        @MainActor
        private final class Recording {
            private let prefs: ScratchDefaults
            private let files: ScratchDirectory
            let settings: AppSettings
            let capture = Microphone()
            let panel = Panel()
            let output = Output()
            let clock = ControlledWaits()
            let queue = DeliveryQueue()
            let coordinator: DictationCoordinator
            private let transcripts = AsyncStream<Transcript>.makeStream()
            private var replies: AsyncStream<Transcript>.Iterator
            private let transcriber: Transcriber

            init() throws {
                prefs = try ScratchDefaults("dictation-field")
                files = try ScratchDirectory("dictation-field")
                let settings = AppSettings(defaults: prefs.defaults, domain: prefs.name)
                settings.dictationEnabled = true
                settings.dictationMode = .toggle
                settings.dictationModel = .redux
                settings.dictationDestination = .copy
                settings.dictationAdaptsCapitalization = true
                settings.dictationPlaysSounds = true
                settings.dictationLiveInsertion = false
                self.settings = settings

                let model = DictationModel.redux
                let installation = files.url.appending(path: model.folderName, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: installation, withIntermediateDirectories: true)
                for file in model.requiredFiles { try Data().write(to: installation.appending(path: file)) }
                let models = DictationModelStore(idleRelease: .oneMinute, root: files.url)
                let injector = TextInjector(
                    clipboardManager: output, settings: settings, deliveryQueue: queue)
                let output = self.output
                let sounds = DictationCueRunner { url in
                    let event: Output.Audio = url.lastPathComponent == "dt-begin.caf" ? .startCue : .stopCue
                    return Sound { output.audio.append(event) }
                }
                replies = transcripts.stream.makeAsyncIterator()
                let transcriber = Transcriber(requests: transcripts.continuation)
                self.transcriber = transcriber
                coordinator = DictationCoordinator(
                    settings: settings, hotKeys: HotKeyManager(defaults: prefs.defaults), models: models,
                    injector: injector, audioDucker: output, capture: capture, cues: sounds, panel: panel,
                    transcribe: { _, _, _ in await transcriber.request() },
                    currentTarget: { nil }, copyText: { output.copies.append($0) }, wait: clock.suspend,
                    confirmEnable: { false }, showMessage: { message, _ in output.messages.append(message) })
            }

            func start(_ editor: ComposerTextView) async throws {
                coordinator.toggle(into: editor)
                let start = try #require(coordinator.startTask)
                await start.value
                try #require(capture.isRecording)
                try #require(coordinator.field?.editor == ObjectIdentifier(editor))
            }

            func nextTranscript() async throws -> Transcript {
                var iterator = replies
                let request = await iterator.next(isolation: #isolation)
                replies = iterator
                return try #require(request)
            }

            func finishTranscript(_ text: String) async throws {
                let finished = try #require(coordinator.transcriptionTask)
                try await nextTranscript().finish(text)
                await finished.value
                await queue.drain()
            }

            func holdDeliveries() -> AsyncStream<Void>.Continuation {
                let gate = AsyncStream<Void>.makeStream()
                queue.enqueue(isAutomatic: false) {
                    var iterator = gate.stream.makeAsyncIterator()
                    _ = await iterator.next()
                }
                return gate.continuation
            }

            func shutdown() {
                coordinator.cancel()
                transcriber.close()
            }
        }

        @MainActor
        private final class Microphone: DictationCapturing {
            var onLevels: (([Float]) -> Void)?
            var onLimit: (() -> Void)?
            var isBluetooth = false
            private(set) var isRecording = false
            private(set) var stopCount = 0
            private var liveSamples: [Float] = []

            func start(microphoneID: String?) async throws { isRecording = true }
            func stop() async -> [Float] {
                isRecording = false
                stopCount += 1
                return [Float](repeating: 0, count: 1_600)
            }

            func snapshot() -> [Float] { liveSamples }
            func stageLiveChunk() {
                liveSamples = [Float](repeating: 0.5, count: 32_000) + [Float](repeating: 0, count: 16_000)
            }
        }

        @MainActor
        private final class Panel: DictationPanelPresenting {
            let state = DictationDisplayState()
            var onAccept: (() -> Void)?
            var onCancel: (() -> Void)?
            private(set) var isVisible = false

            func show() { isVisible = true }
            func close() { isVisible = false }
        }

        @MainActor
        private final class Output: DictationAudioDucking, PasteboardCaptureControlling {
            enum Audio { case startCue, duck, restore, stopCue, fadeUp }

            var audio: [Audio] = []
            var copies: [String] = []
            var messages: [String] = []

            func begin() { audio.append(.duck) }
            func end() { audio.append(.fadeUp) }
            func restoreImmediately() { audio.append(.restore) }
            func pauseCapture() {}
            func resumeCapture() {}
            func prepareForTinycastPasteboardMutation() {}
            func synchronizeAfterTinycastPasteboardMutation(changeCount: Int) {}
        }

        private struct Sound: DictationCueRunner.Sound {
            let onPlay: () -> Void
            func play() -> Bool { onPlay(); return true }
            func stop() -> Bool { true }
        }

        @MainActor
        private final class Transcriber {
            let requests: AsyncStream<Transcript>.Continuation
            private var pending: Transcript?
            private var closed = false

            init(requests: AsyncStream<Transcript>.Continuation) { self.requests = requests }

            func request() async -> String {
                guard !closed else { return "" }
                return await withCheckedContinuation { response in
                    let request = Transcript(response)
                    pending = request
                    requests.yield(request)
                }
            }

            func close() {
                closed = true
                requests.finish()
                pending?.finish("")
            }
        }

        @MainActor
        private final class Transcript {
            private var response: CheckedContinuation<String, Never>?

            init(_ response: CheckedContinuation<String, Never>) { self.response = response }

            func finish(_ text: String) {
                let response = self.response
                self.response = nil
                response?.resume(returning: text)
            }
        }

        @MainActor
        @Observable
        fileprivate final class Draft {
            let id = UUID()
            var text: String

            init(_ text: String) { self.text = text }
        }

        private struct Composer: View {
            let draft: Draft?
            let coordinator: DictationCoordinator
            let handle: ComposerTextViewHandle
            @State private var targeted = false

            var body: some View {
                if let draft {
                    @Bindable var draft = draft
                    ChatComposerTextView(
                        text: $draft.text, focusKey: draft.id, maximumTextHeight: 180, handle: handle,
                        isFileDragTargeted: $targeted, onDropFiles: { _ in },
                        onInvalidate: { coordinator.cancel(in: $0) }, onSubmit: {})
                }
            }
        }

        @MainActor
        private final class ComposerWindow {
            private let window: NSWindow
            private var hosting: NSHostingView<Composer>?
            private let coordinator: DictationCoordinator
            private let handle = ComposerTextViewHandle()

            var editor: ComposerTextView? { handle.textView }

            init(draft: Draft, coordinator: DictationCoordinator) {
                self.coordinator = coordinator
                window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 500, height: 200),
                    styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                let hosting = NSHostingView(
                    rootView: Composer(draft: draft, coordinator: coordinator, handle: handle))
                self.hosting = hosting
                window.contentView = hosting
                hosting.layoutSubtreeIfNeeded()
            }

            func show(_ draft: Draft) {
                hosting?.rootView = Composer(draft: draft, coordinator: coordinator, handle: handle)
                hosting?.layoutSubtreeIfNeeded()
            }

            func close() {
                guard let hosting else { return }
                hosting.rootView = Composer(draft: nil, coordinator: coordinator, handle: handle)
                hosting.layoutSubtreeIfNeeded()
                window.contentView = nil
                self.hosting = nil
                window.close()
            }

            isolated deinit { close() }
        }
    }
}
