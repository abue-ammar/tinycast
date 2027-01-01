import AppKit
import Testing

@testable import Tinycast

extension ExtensionsSuite.Runtime {
    @MainActor
    @Suite("Session", .timeLimit(.minutes(1)))
    struct ExtensionSessionTests {
        private let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("extension-session")
        }

        // MARK: Against a stub

        @Test func standardErrorKeepsOnlyTheLatestBytes() {
            var tail = ExtensionSession.StandardErrorTail(limit: 5)
            tail.append(Data("1234".utf8))
            tail.append(Data("567".utf8))
            #expect(tail.text == "34567")

            tail.append(Data("an oversized chunk".utf8))
            #expect(tail.text == "chunk")
        }

        @Test func standardErrorDecodesUTF8AcrossWritesAndAtTheCutoff() {
            var tail = ExtensionSession.StandardErrorTail(limit: 6)
            let emoji = Data("🙂".utf8)
            tail.append(Data("x".utf8) + emoji.prefix(1))
            tail.append(Data(emoji.dropFirst()))
            #expect(tail.text == "x🙂")

            tail.append(Data("new".utf8))
            #expect(tail.text == "new")

            tail.append(Data([0xFF, 0x59]))
            #expect(tail.text == "new�Y")
        }

        @Test func aFailedSpawnEndsTheSessionOnce() {
            let session = session(running: URL(filePath: "/nonexistent/extension"), command: "greet")
            var goneCount = 0
            session.onGone = { goneCount += 1 }
            #expect(throws: (any Error).self) { try session.launch() }
            #expect(session.state == .gone)
            #expect(goneCount == 1)
        }

        @Test func aClosedOutputPipeDoesNotReleaseALiveWorkerForReplacement() async throws {
            let executable = scratch.url.appending(path: "close-output")
            try Data("#!/bin/sh\nexec 1>&-\nexec /bin/sleep 2\n".utf8).write(to: executable)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            let run = session(running: executable, command: "run", stopTimeout: .milliseconds(200))
            try run.launch()
            let pid = try #require(run.processIdentifier)
            await run.waitForExit()
            #expect(kill(pid, 0) == -1)
        }

        @Test func actionFailuresAreDeliveredOnlyToTheCurrentScreenWhileRunning() async throws {
            let run = try await stub("action-failure")
            var failures = 0
            run.onActionFailure = { failures += 1 }
            try run.launch()
            await renders(1, in: run)

            run.present("detail")
            await renders(2, in: run)
            #expect(failures == 1)

            run.send(.action("late"))
            run.stop(.closed)
            await ends(run)
            #expect(run.revision == 3)
            #expect(failures == 1)
        }

        @Test func invalidationSuppressesLateFailuresFromClosingMenuActions() async throws {
            let run = try await stub("action-failure")
            var failures = 0
            run.onActionFailure = { failures += 1 }
            try run.launch()
            await renders(1, in: run)

            run.send(.action("late"))
            run.stop(.closed, finishingMenuAction: true)
            run.invalidate(.extensionsOff)
            await ends(run)
            #expect(failures == 0)
        }

        @Test func aRejectedFormSubmitKeepsItsDraftAndCanBeRetried() async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub("recoverable-form") { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)
            let form = try #require(screen.form)
            form.set(.text("second"), for: "team")
            form.set(.text("2026-11-01"), for: "day")
            form.set(.text("02:30"), for: "time")
            form.focusedField = "team"

            screen.submitForm()
            screen.submitForm()
            screen.perform("save")
            var reported = reports.makeAsyncIterator()
            guard case .copy(let payload)? = await reported.next() else {
                Issue.record("Expected the submitted values.")
                return
            }
            let submitted = try JSONDecoder().decode(
                [String: ExtensionUI.Form.Value].self, from: Data(payload.utf8))
            #expect(
                submitted == [
                    "title": .text(""), "team": .text("second"), "day": .text("2026-11-01"),
                    "time": .text("02:30")
                ])
            #expect(form.isSubmitting)
            #expect(form.values == submitted)

            run.send(.action("invalid"))
            #expect(await reported.next() == .copy(text: "invalid"))
            #expect(!form.isSubmitting)
            #expect(form.values == submitted)
            #expect(form.focusedField == "title")
            #expect(form.validation?.fieldErrors == ["title": "Enter a title."])
            form.set(.text("Draft title"), for: "title")
            #expect(form.validation?.fieldErrors.isEmpty == true)

            screen.submitForm()
            _ = await reported.next()
            form.set(.text("Newer title"), for: "title")
            run.send(.action("offline"))
            #expect(await reported.next() == .copy(text: "offline"))
            #expect(!form.isSubmitting)
            #expect(form.validation?.message == "Couldn’t submit the form. Try again.")
            #expect(form.text(of: "title") == "Newer title")
            #expect(form.text(of: "team") == "second")

            screen.submitForm()
            _ = await reported.next()
            run.send(.action("saved"))
            #expect(await reported.next() == .copy(text: "saved"))
            #expect(!form.isSubmitting)
            #expect(form.validation == nil)
            #expect(
                form.values == [
                    "title": .text(""), "team": .text("first"), "day": .text("2026-03-08"),
                    "time": .text("01:30")
                ])
            screen.close()
            await ends(run)
        }

        @Test(arguments: ["preview-list", "preview-paged-list"])
        func aPreviewFollowsTheSelectedRowAndItsQuery(_ command: String) async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub(command) { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "preview:a:"))
            #expect(screen.isLoadingPreview)

            palette.selection = 1
            screen.select("b")
            #expect(await reported.next() == .copy(text: "preview:b:"))
            let first = try #require(screen.preview)
            #expect(first.detail?.markdown == "b:")
            #expect(first.detail?.metadata == [.init(label: "Item", value: "b")])
            screen.perform("inspect", fromPreview: first.request)
            #expect(await reported.next() == .copy(text: "action:b:"))

            screen.perform("reorder")
            #expect(await reported.next() == .copy(text: "reorder"))
            if command == "preview-paged-list" {
                #expect(await reported.next() == .copy(text: "preview:b:"))
            }
            #expect(palette.selection == 0)
            #expect(screen.preview?.detail?.markdown == "b:")
            let reordered = try #require(screen.preview)

            palette.query = "b"
            #expect(screen.preview == nil)
            screen.perform("inspect", fromPreview: reordered.request)
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "preview:b:b"))
            #expect(screen.preview?.detail?.markdown == "b:b")

            palette.query = ""
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "preview:b:"))
            let latest = try #require(screen.preview)
            #expect(latest.request != reordered.request)
            screen.perform("inspect", fromPreview: reordered.request)
            screen.perform("inspect", fromPreview: latest.request)
            #expect(await reported.next() == .copy(text: "action:b:"))

            screen.perform("remove")
            #expect(await reported.next() == .copy(text: "remove"))
            #expect(await reported.next() == .copy(text: "preview:c:"))
            #expect(screen.preview?.detail?.markdown == "c:")
            screen.perform("inspect", fromPreview: latest.request)
            screen.perform("inspect", fromPreview: try #require(screen.preview?.request))
            #expect(await reported.next() == .copy(text: "action:c:"))
            screen.close()
            await ends(run)
            #expect(screen.preview == nil)
        }

        @Test func aPlainListDoesNotRequestPreviews() async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub("plain-list") { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)
            palette.selection = 1
            screen.select("b")
            screen.perform("barrier")
            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "action"))
            #expect(screen.preview == nil)
            #expect(!screen.isLoadingPreview)
            screen.close()
            await ends(run)
        }

        @Test(arguments: [false, true], [false, true])
        func quickLookCompletesOnlyForTheCurrentTarget(isCurrent: Bool, lookupFails: Bool) async throws {
            let pending = AsyncStream<CheckedContinuation<URL, any Error>>.makeStream()
            let url = scratch.url.appending(path: "preview.txt")
            let target = ExtensionQuickLookSession.Target(
                file: .init(selection: "file"), screenToken: UUID(), previewID: UUID())
            var toggledURLs: [URL] = []
            var failures = 0
            let quickLook = ExtensionQuickLookSession(
                resolveURL: { _ in
                    try await withCheckedThrowingContinuation { pending.continuation.yield($0) }
                },
                togglePanel: { toggledURLs.append($0) }, closePanel: {}, showFailure: { failures += 1 })

            let palette = PaletteState()
            palette.noteVisible(true)
            let task = quickLook.toggle(target) { palette.isVisible }
            var requests = pending.stream.makeAsyncIterator()
            let complete = try #require(await requests.next())
            palette.noteVisible(isCurrent)
            if lookupFails {
                complete.resume(throwing: ExtensionWire.HostCallError.fileUnavailable)
            } else {
                complete.resume(returning: url)
            }
            await task.value

            #expect(toggledURLs == (isCurrent && !lookupFails ? [url] : []))
            #expect(failures == (isCurrent && lookupFails ? 1 : 0))
        }

        @Test func aNewPreviewOfTheSameFileCancelsTheOldQuickLookLookup() async throws {
            let pending = AsyncStream<CheckedContinuation<URL, Never>>.makeStream()
            let file = ExtensionWire.FileTarget(selection: "file")
            let screenToken = UUID()
            let target = ExtensionQuickLookSession.Target(
                file: file, screenToken: screenToken, previewID: UUID())
            var toggles = 0
            var dismissals = 0
            let quickLook = ExtensionQuickLookSession(
                resolveURL: { _ in await withCheckedContinuation { pending.continuation.yield($0) } },
                togglePanel: { _ in toggles += 1 }, closePanel: { dismissals += 1 },
                showFailure: { Issue.record("Unexpected Quick Look failure.") })

            let task = quickLook.toggle(target) { true }
            var requests = pending.stream.makeAsyncIterator()
            let complete = try #require(await requests.next())
            quickLook.closeIfTargetChanged(to: target)
            #expect(!task.isCancelled)
            #expect(dismissals == 0)

            let replacement = ExtensionQuickLookSession.Target(
                file: file, screenToken: screenToken, previewID: UUID())
            quickLook.closeIfTargetChanged(to: replacement)
            #expect(task.isCancelled)
            quickLook.close()

            complete.resume(returning: scratch.url.appending(path: "preview.txt"))
            await task.value
            #expect(toggles == 0)
            #expect(dismissals == 1)
        }

        @Test func changingSelectionClosesQuickLookAndUsesTheNewPreview() async throws {
            let reports = AsyncStream<ExtensionWire.HostCall>.makeStream()
            let shown = AsyncStream<URL>.makeStream()
            let run = try await stub("preview-quick-look") { reports.continuation.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            palette.noteVisible(true)
            let root = scratch.url
            var dismissals = 0
            let quickLook = ExtensionQuickLookSession(
                resolveURL: { root.appending(path: $0.selection) },
                togglePanel: { shown.continuation.yield($0) }, closePanel: { dismissals += 1 },
                showFailure: { Issue.record("Unexpected Quick Look failure.") })
            let screen = ExtensionScreenSession(
                run: run, palette: palette, allowsFileAccess: true, quickLook: quickLook)
            defer { screen.close() }
            try run.launch()
            var reported = reports.stream.makeAsyncIterator()
            var previews = shown.stream.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "preview:a:"))

            palette.selection = 1
            screen.select("b")
            #expect(await reported.next() == .copy(text: "preview:b:"))
            screen.showQuickLook(try #require(screen.quickLookTarget))
            #expect(await previews.next() == root.appending(path: "b"))

            palette.selection = 2
            screen.select("c")
            #expect(dismissals == 1)
            #expect(await reported.next() == .copy(text: "preview:c:"))
            screen.showQuickLook(try #require(screen.quickLookTarget))
            #expect(await previews.next() == root.appending(path: "c"))

            screen.close()
            #expect(dismissals == 2)
            await ends(run)
        }

        @Test func previewRetryKeepsTheItemButDropsItsResultAfterSelectionChanges() async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub("preview-retry") { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            var reported = reports.makeAsyncIterator()

            _ = await reported.next()
            let failure = try #require(screen.failedPreview)
            #expect(!screen.isLoadingPreview)
            screen.retryPreview(failure)
            screen.retryPreview(failure)
            guard case .copy(let payload)? = await reported.next() else {
                Issue.record("Expected the retry request.")
                return
            }
            let retry = try JSONDecoder().decode(ExtensionWire.PreviewRequest.self, from: Data(payload.utf8))
            #expect(retry.id != failure.id)
            #expect(retry.itemID == failure.itemID)
            #expect(retry.query == failure.query)
            #expect(retry.filterID == failure.filterID)
            #expect(screen.isLoadingPreview)
            #expect(screen.failedPreview == nil)

            palette.selection = 1
            screen.select("b")
            screen.retryPreview(failure)
            _ = await reported.next()
            #expect(screen.preview?.request.itemID == "b")
            #expect(screen.preview?.detail == nil)
            #expect(screen.failedPreview == nil)
            #expect(!screen.isLoadingPreview)

            palette.selection = 0
            screen.select("a")
            _ = await reported.next()
            #expect(screen.preview?.detail?.markdown == "a:")
            screen.close()
            await ends(run)
        }

        @Test func aCancelledGridImageHoldsItsSlotUntilTheWorkerFinishes() async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub("grid-images") { report.yield($0) }
            run.isShown = true
            try run.launch()
            let tasks = Dictionary(
                uniqueKeysWithValues: (0..<6).map { index in
                    let key = "image-\(index)"
                    return (key, Task { await run.loadImage(key, on: nil) })
                })
            defer {
                for task in tasks.values { task.cancel() }
                run.stop(.closed)
            }
            var reported = reports.makeAsyncIterator()
            var active: Set<String> = []
            for _ in 0..<4 {
                guard case .copy(let text)? = await reported.next(), text.hasPrefix("load:") else {
                    Issue.record("Expected a Grid image request")
                    return
                }
                active.insert(String(text.dropFirst("load:".count)))
            }
            #expect(active.count == 4)

            let key = try #require(active.first)
            let offscreen = try #require(tasks[key])
            offscreen.cancel()
            #expect(await offscreen.value == nil)
            #expect(await reported.next() == .copy(text: "cancel:\(key)"))
            run.send(.action("barrier"))
            #expect(await reported.next() == .copy(text: "barrier"))
            run.send(.action(key))
            guard case .copy(let next)? = await reported.next(), next.hasPrefix("load:") else {
                Issue.record("An image should start once the cancelled load finishes")
                return
            }
            #expect(!active.contains(String(next.dropFirst("load:".count))))

            run.stop(.closed)
            await ends(run)
            for task in tasks.values { #expect(await task.value == nil) }
        }

        @Test func aRenderOlderThanTheLastOneIsDropped() async throws {
            let (calls, call) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let session = try await stub("stale") { call.yield($0) }
            var shown: [Int] = []
            session.onUIChange = { [unowned session] _ in shown.append(session.revision) }
            try session.launch()
            var iterator = calls.makeAsyncIterator()
            let request = await iterator.next()
            #expect(request == .readClipboard)
            #expect(shown == [2])
            #expect(session.revision == 2)
            #expect(session.ui == .detail(ExtensionUI.Detail(markdown: "two")))
        }

        @Test(arguments: ["paged-list", "paged-grid"])
        func previousResultsStayVisibleButCannotActDuringANewSearch(_ command: String) async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub(command) { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "load::first"))
            let old = try #require(screen.actions(at: 0).primary)
            palette.query = "closing"
            #expect(screen.actions(at: 0).primary == nil)
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "load:closing:first"))
            #expect(screen.isLoading)
            #expect(screen.ui?.rows.map(\.id) == ["new-1", "new-2"])
            #expect(!screen.actions(at: 0).hasMenuRows)
            screen.perform(old)

            palette.query = "old"
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "load:old:first"))
            #expect(screen.actions(at: 0).primary?.action.id == "mark-old-1")
            screen.loadNextPage(try #require(screen.nextPage))
            #expect(await reported.next() == .copy(text: "load:old:tail"))
            #expect(screen.isLoading)
            #expect(screen.actions(at: 0).primary?.action.id == "mark-old-1")
        }

        @Test(arguments: ["paged-list", "paged-grid"])
        func markingAnItemOnALaterPageKeepsTheHighlight(_ command: String) async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub(command) { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "load::first"))
            screen.loadNextPage(try #require(screen.nextPage))
            #expect(await reported.next() == .copy(text: "load::tail"))
            let generation = screen.selectionGeneration
            palette.selection = 2
            let mark = try #require(screen.actions(at: palette.selection).primary)
            screen.perform(mark)
            #expect(await reported.next() == .copy(text: "mark-new-3"))
            #expect(await reported.next() == .copy(text: "load::first"))
            try #require(screen.ui?.rows.count == 3)
            #expect(palette.selection == 2)
            #expect(await reported.next() == .copy(text: "load::tail"))
            #expect(screen.selectionGeneration != generation)
            #expect(screen.actions(at: palette.selection).rowID == "new-3")
            #expect(screen.nextPage?.cursor == "end")
            #expect(!screen.isLoading)
        }

        @Test(arguments: ["paged-list", "paged-grid"])
        func pagingIgnoresAnOldQueryAfterAnActionClearsIt(_ command: String) async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub(command) { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            palette.query = "old"
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "load:old:first"))
            let old = try #require(screen.nextPage)
            screen.select(command == "paged-list" ? "old-2" : "old-1")
            #expect(await reported.next() == .copy(text: "load:old:tail"))
            screen.loadNextPage(old)
            screen.loadNextPage(old)
            #expect(screen.isLoading)
            screen.perform("reset")
            #expect(
                await reported.next() == .copy(text: "retained:\(old.generation.uuidString.lowercased())"))
            #expect(await reported.next() == .copy(text: "load::first"))
            #expect(palette.query.isEmpty)
            #expect(screen.ui?.rows.map(\.id) == ["new-1", "new-2"])
            let tail = try #require(screen.nextPage)
            #expect(tail.generation != old.generation)
            #expect(tail.cursor == old.cursor)
            screen.loadNextPage(old)
            screen.loadNextPage(tail)
            screen.loadNextPage(tail)
            #expect(await reported.next() == .copy(text: "load::tail"))
            #expect(screen.ui?.rows.map(\.id) == ["new-1", "new-2", "new-3"])
            if case .list(let list) = screen.ui {
                #expect(list.sections.map(\.subtitle) == ["new-1", "new-2"])
            } else if case .grid(let grid) = screen.ui {
                #expect(grid.sections.map(\.subtitle) == ["new-1", "new-2"])
                #expect(grid.layout == .init(aspectRatio: 1.5, contentMode: .fill, inset: 6))
            }
            screen.loadNextPage(try #require(screen.nextPage))
            #expect(await reported.next() == .copy(text: "load::end"))
            #expect(screen.ui?.rows.map(\.id) == ["new-1", "new-2", "new-3"])
            #expect(screen.nextPage == nil)
            #expect(!screen.isLoading)

            palette.selection = 2
            screen.noteScroll(.item("new-3"), on: nil)
            screen.perform("push")
            await renders(2, in: run)
            try #require(screen.pop())
            #expect(await reported.next() == .copy(text: "load::first"))
            #expect(await reported.next() == .copy(text: "load::tail"))
            #expect(await reported.next() == .copy(text: "load::end"))
            let rows = try #require(screen.ui?.rows)
            try #require(rows.indices.contains(palette.selection))
            #expect(rows[palette.selection].id == "new-3")
            #expect(screen.scrollToRestore == .item("new-3"))

            palette.query = "closing"
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "load:closing:first"))
            #expect(screen.ui?.rows.map(\.id) == ["new-1", "new-2", "new-3"])
            screen.close()
            run.onPage = { _, _ in Issue.record("A stopping session received a page") }
            await ends(run)
        }

        @Test func aRequestAfterStopIsAnsweredAndTheProcessExitsOnItsOwn() async throws {
            var calls: [ExtensionWire.HostCall] = []
            // Outlasts the suite's time limit, so a kill can't pass for the process's own exit.
            let session = try await stub("late", stopTimeout: .seconds(600)) { calls.append($0) }
            try session.launch()
            await renders(1, in: session)
            session.stop(.closed)
            await ends(session)
            #expect(session.state == .gone)
            #expect(calls == [.copy(text: "closed")])
        }

        @Test(arguments: [true, false])
        func onlyAFinishingMenuActionCanLaunchAfterStop(_ finishingMenuAction: Bool) async throws {
            var calls: [ExtensionWire.HostCall] = []
            let run = try await stub("late-launch") { calls.append($0) }
            try run.launch()
            await renders(1, in: run)
            run.stop(.closed, finishingMenuAction: finishingMenuAction)
            await ends(run)
            let launch = ExtensionWire.HostCall.launch(
                command: "search", arguments: ["query": "late"], context: nil, inBackground: false)
            #expect(calls == (finishingMenuAction ? [launch] : []))
            #expect(run.ui == .detail(.init(markdown: finishingMenuAction ? "accepted" : "failure")))
        }

        @Test func backRejectsTheChildsLaunchAndAcceptsTheRestoredScreensLaunch() async throws {
            var calls: [ExtensionWire.HostCall] = []
            let run = try await stub("screen-launch") { calls.append($0) }
            try run.launch()
            await renders(1, in: run)
            run.present("child")
            await renders(2, in: run)
            run.present(nil)
            await renders(3, in: run)
            let root = try #require(run.screen)
            #expect(
                calls == [.launch(command: "search", context: nil, inBackground: false, origin: root.token)])
            run.stop(.closed)
            await ends(run)
        }

        @Test(arguments: ["filtered-paged-list", "filtered-paged-grid"])
        func aBoundedSearchRestoresSelectionAndNewSearchesCanPage(_ command: String) async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub(command) { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            palette.query = "endless"
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "load:personal:endless:first"))
            for index in 1..<32 {
                screen.loadNextPage(try #require(screen.nextPage))
                #expect(await reported.next() == .copy(text: "load:personal:endless:\(index)"))
            }
            #expect(screen.reachedPageLimit)
            #expect(screen.nextPage == nil)
            #expect(screen.failedPage == nil)
            #expect(!screen.isLoading)
            palette.selection = 31
            screen.select("31")
            screen.perform("push")
            await renders(2, in: run)
            try #require(screen.pop())
            #expect(await reported.next() == .copy(text: "load:personal:endless:first"))
            for index in 1..<32 {
                #expect(await reported.next() == .copy(text: "load:personal:endless:\(index)"))
            }
            #expect(screen.reachedPageLimit)
            #expect(screen.actions(at: palette.selection).rowID == "31")

            screen.selectFilter("work")
            #expect(await reported.next() == .copy(text: "load:work:endless:first"))
            #expect(!screen.reachedPageLimit)
            let tail = try #require(screen.nextPage)
            palette.query = "other"
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "load:work:other:first"))
            #expect(!screen.reachedPageLimit)
            #expect(screen.selectionGeneration != tail.generation)
            screen.close()
            screen.close()
            await ends(run)
            report.finish()
            #expect(await reported.next() == nil)
        }

        @Test(arguments: ["filtered-paged-list", "filtered-paged-grid"])
        func switchingIdenticallyNamedFiltersDropsOldPagesAndRetryKeepsTheSearch(
            _ command: String
        ) async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub(command) { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            palette.query = "keep"
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "load:personal:keep:first"))
            let choices = try #require(screen.filter?.choices)
            #expect(choices.prefix(2).map(\.title) == ["Local", "Local"])
            if command.hasSuffix("grid") {
                #expect(screen.filter?.groups.map(\.title) == ["Personal", "Work"])
                #expect(choices[1].subtitle == "Assigned bookmarks")
                #expect(choices[1].image == .symbol("briefcase"))
            }
            #expect(screen.filterID == "personal")
            let old = try #require(screen.nextPage)
            screen.loadNextPage(old)
            #expect(await reported.next() == .copy(text: "load:personal:keep:tail"))
            screen.perform("reset-late")

            screen.selectFilter("work")
            screen.selectFilter("work")
            screen.selectFilter("unknown")
            #expect(screen.filterID == "work")
            #expect(screen.ui?.rows.isEmpty == true)
            #expect(screen.emptyState == nil)
            #expect(await reported.next() == .copy(text: "load:work:keep:first"))
            #expect(palette.query == "keep")
            #expect(screen.ui?.rows.isEmpty == true)
            #expect(screen.nextPage == nil)
            #expect(screen.emptyState?.kind == .failure)

            let retry = try #require(screen.emptyState?.action)
            screen.perform(retry.id)
            #expect(await reported.next() == .copy(text: "retry"))
            #expect(await reported.next() == .copy(text: "load:work:keep:first"))
            #expect(screen.emptyState == nil)
            let tail = try #require(screen.nextPage)
            #expect(tail.filterID == "work")
            #expect(tail.generation != old.generation)
            screen.loadNextPage(old)
            screen.loadNextPage(tail)
            #expect(await reported.next() == .copy(text: "load:work:keep:tail"))
            #expect(screen.ui?.rows.map(\.id) == ["work", "work-next"])

            palette.selection = 1
            screen.perform("push")
            await renders(3, in: run)
            try #require(screen.pop())
            #expect(await reported.next() == .copy(text: "load:work:keep:first"))
            #expect(await reported.next() == .copy(text: "load:work:keep:tail"))
            #expect(screen.filterID == "work")
            #expect(palette.query == "keep")
            #expect(palette.selection == 1)

            palette.query = "missing"
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "load:work:missing:first"))
            #expect(screen.emptyState?.kind == .noMatches)
            #expect(!screen.isLoading)
            screen.selectFilter("empty")
            #expect(screen.isLoading)
            #expect(screen.emptyState == nil)
            #expect(await reported.next() == .copy(text: "load:empty:missing:first"))
            #expect(!screen.isLoading)
            #expect(screen.emptyState?.kind == .noData)
            #expect(screen.emptyState?.action == nil)
            screen.selectFilter("denied")
            #expect(await reported.next() == .copy(text: "load:denied:missing:first"))
            #expect(screen.emptyState?.kind == .permissionDenied)

            screen.close()
            await ends(run)
            report.finish()
            #expect(await reported.next() == nil)
        }

        @Test(arguments: ["recovery-paged-list", "recovery-paged-grid"])
        func aFailedPageRetriesInPlaceAndRejectsAnOlderAttempt(_ command: String) async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub(command) { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: ":first:load"))
            let tail = try #require(screen.nextPage)
            palette.selection = 1
            screen.loadNextPage(tail)
            #expect(await reported.next() == .copy(text: ":tail:load"))
            #expect(screen.ui?.rows.map(\.id) == ["first", "second"])
            #expect(screen.failedPage == tail)
            #expect(screen.nextPage == nil)
            #expect(!screen.isLoading)
            screen.select("second")
            screen.loadNextPage(tail)
            screen.retryPage(tail)
            screen.retryPage(tail)
            #expect(await reported.next() == .copy(text: ":tail:retry"))
            #expect(screen.ui?.rows.map(\.id) == ["first", "second", "third"])
            #expect(palette.selection == 1)
            #expect(screen.failedPage == nil)

            palette.query = "offline"
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "offline:first:load"))
            let first = try #require(screen.failedPage)
            #expect(first.cursor == nil)
            #expect(screen.ui?.rows.isEmpty == true)
            #expect(screen.emptyState == nil)
            screen.retryPage(tail)
            screen.retryPage(first)
            #expect(await reported.next() == .copy(text: "offline:first:retry"))
            #expect(screen.ui?.rows.map(\.id) == ["recovered"])
            #expect(palette.query == "offline")
            #expect(palette.selection == 0)
            #expect(screen.failedPage == nil)

            screen.close()
            await ends(run)
        }

        @Test(arguments: [("saved-filter", "work"), ("missing-filter", "personal")])
        func theInitialFilterAppliesOnlyToTheFirstSearch(_ command: String, _ initial: String) async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub(command) { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: initial))
            #expect(screen.filterID == initial)
            screen.perform("restore")
            await renders(2, in: run)
            #expect(screen.filterID == initial)
            #expect(screen.filter?.choices.prefix(2).map(\.id) == ["personal", "work"])

            screen.selectFilter("empty")
            #expect(await reported.next() == .copy(text: "empty"))
            screen.perform("remove")
            #expect(await reported.next() == .copy(text: "personal"))
            screen.perform("restore")
            await renders(4, in: run)
            #expect(screen.filterID == "personal")
            screen.perform("barrier")
            #expect(await reported.next() == .copy(text: "barrier"))
            screen.close()
            await ends(run)
        }

        @Test func theFirstPageUsesTheSavedFilterAndBackKeepsTheUsersChoice() async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub("filtered-saved-paged-grid") { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            try #require(await reported.next() == .copy(text: "load:work::first"))
            #expect(screen.filterID == "work")
            screen.selectFilter("personal")
            #expect(await reported.next() == .copy(text: "load:personal::first"))
            screen.perform("push")
            await renders(2, in: run)
            try #require(screen.pop())
            #expect(await reported.next() == .copy(text: "load:personal::first"))
            #expect(screen.filterID == "personal")
            screen.close()
            await ends(run)
        }

        @Test func collectionControlsLandOnceAndAReplacementKeepsTheUsersQuery() async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let run = try await stub("controlled-list") { report.yield($0) }
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "seed"))
            #expect(palette.query == "seed")
            #expect(palette.selection == 1)

            palette.query = "typed"
            screen.queryChanged(to: palette.query)
            #expect(await reported.next() == .copy(text: "typed"))
            screen.perform("refresh")
            await renders(2, in: run)
            #expect(screen.ui?.rows.map(\.id) == ["c", "d"])
            #expect(palette.query == "typed")
            #expect(palette.selection == 1)

            screen.perform("request")
            #expect(await reported.next() == .copy(text: "preset"))
            #expect(palette.query == "preset")
            #expect(palette.selection == 0)

            screen.close()
            await ends(run)
        }

        @Test func switchingBetweenListAndGridKeepsTheSearchAndSelectedItem() async throws {
            let run = try await stub("layout-switch")
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)

            palette.query = "rain"
            screen.queryChanged(to: palette.query)
            let listAction = try #require(screen.actions(at: palette.selection).primary)
            let listFollowToken = palette.followToken
            screen.perform(listAction)
            await renders(2, in: run)

            #expect(palette.query == "rain")
            #expect(palette.selection == 1)
            #expect(screen.actions(at: palette.selection).rowID == "a")
            #expect(palette.followToken != listFollowToken)

            let gridAction = try #require(screen.actions(at: palette.selection).primary)
            screen.perform(gridAction)
            await renders(3, in: run)

            #expect(palette.query == "rain")
            #expect(palette.selection == 0)
            #expect(screen.actions(at: palette.selection).rowID == "a")

            screen.close()
            await ends(run)
        }

        @Test func stoppingRetiresTheConfirmationAndKeepsDrainingOrdinaryCalls() async throws {
            let executable = try await stubExecutable()
            let (choices, presented) = AsyncStream.makeStream(of: (@MainActor (Bool) -> Void).self)
            var callbacks = choices.makeAsyncIterator()
            var copies: [String] = []
            var dismissals = 0
            let perform: ExtensionSession.Perform = { call in
                if case .copy(let text) = call { copies.append(text) }
                guard case .confirm = call else { return .reply(.success(nil)) }
                return .interaction { choose in
                    presented.yield(choose)
                    return {
                        dismissals += 1
                        choose(false)
                    }
                }
            }
            let first = session(
                running: executable, command: "confirm", stopTimeout: .seconds(90), perform: perform)
            var firstReplies: [String] = []
            first.onUIChange = { [weak first] _ in
                guard let first, first.state != .gone, first.revision > 1,
                    case .detail(let detail)? = first.ui
                else { return }
                firstReplies.append(detail.markdown)
            }
            try first.launch()
            let oldChoice = try #require(await callbacks.next())
            await renders(2, in: first)
            #expect(firstReplies == ["2:empty"])
            first.stop(.closed)
            #expect(dismissals == 1)
            await ends(first)
            #expect(firstReplies == ["2:empty", "1:false", "3:empty", "4:false"])

            let second = session(
                running: executable, command: "confirm", stopTimeout: .seconds(90), perform: perform)
            try second.launch()
            let newChoice = try #require(await callbacks.next())
            await renders(2, in: second)
            oldChoice(false)
            newChoice(true)
            newChoice(false)
            await renders(3, in: second)
            #expect(second.ui == .detail(.init(markdown: "1:true")))
            second.stop(.closed)
            await ends(second)
            #expect(second.revision == 5)
            #expect(copies == ["while pending", "closed", "while pending", "closed"])
            #expect(dismissals == 1)
        }

        @Test func aWorkerExitDismissesItsConfirmation() async throws {
            let executable = try await stubExecutable()
            var dismissals = 0
            let run = session(
                running: executable, command: "confirm",
                perform: { call in
                    guard case .confirm = call else { return .reply(.success(nil)) }
                    return .interaction { _ in { dismissals += 1 } }
                })
            try run.launch()
            await renders(2, in: run)
            run.send(.action("exit"))
            await ends(run)
            #expect(dismissals == 1)
        }

        @Test(arguments: [false, true])
        func aClosingMenuActionCanShowItsResultUntilAnotherRunTakesOver(_ superseded: Bool) async throws {
            let pill = ToastPill()
            let run = session(
                running: try await stubExecutable(), command: "menu-toast", presentToast: pill.present)
            try run.launch()
            await renders(1, in: run)
            run.send(.action("save"))
            run.stop(.closed, finishingMenuAction: true)
            if superseded { run.stop(.anotherCommand) }
            await ends(run)

            #expect(run.ui == .detail(.init(markdown: String(!superseded))))
            #expect(pill.messages == (superseded ? [] : ["Saved"]))
            #expect(pill.dismissals == 0)
        }

        @Test(arguments: [false, true], [false, true])
        func aClosingMenuActionCanFinishItsPickerUnlessSuperseded(
            closesBeforeRequest: Bool, superseded: Bool
        ) async throws {
            let (requests, started) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let (choices, choose) = AsyncStream.makeStream(of: Bool.self)
            let run = session(
                running: try await stubExecutable(), command: "menu-open-with",
                perform: { call in
                    .asyncReply(keepsVisible: true, cancellation: .success(.bool(false))) {
                        started.yield(call)
                        for await choice in choices { return .success(.bool(choice)) }
                        return .success(.bool(false))
                    }
                })
            run.onGone = { started.finish() }
            try run.launch()
            await renders(1, in: run)
            run.send(.action("choose"))
            if closesBeforeRequest { run.stop(.closed, finishingMenuAction: true) }
            var iterator = requests.makeAsyncIterator()
            let call = try #require(await iterator.next())
            #expect(call == .fileOperation(.openWith, target: .init(selection: "input")))
            if !closesBeforeRequest { run.stop(.closed, finishingMenuAction: true) }
            #expect(run.hasForegroundReply)
            if superseded { run.stop(.anotherCommand) }
            choose.yield(true)
            await ends(run)
            #expect(!run.hasForegroundReply)
            #expect(run.ui == .detail(.init(markdown: String(!superseded))))
        }

        @Test func aToastWaitEndsOnAPressAChangedActionOrAStop() async throws {
            let (reports, report) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let pill = ToastPill()
            let run = session(
                running: try await stubExecutable(), command: "toast", presentToast: pill.present,
                record: { report.yield($0) })
            try run.launch()

            var reported = reports.makeAsyncIterator()
            #expect(await reported.next() == .copy(text: "1:true"))
            run.send(.action("keep"))
            #expect(await reported.next() == .copy(text: "3:true"))
            run.send(.action("change"))
            #expect(await reported.next() == .copy(text: "2:false"))
            #expect(await reported.next() == .copy(text: "4:true"))
            pill.press()
            #expect(await reported.next() == .copy(text: "5:true"))
            run.send(.action("late"))
            #expect(await reported.next() == .copy(text: "6:false"))
            #expect(await reported.next() == .copy(text: "7:false"))
            run.send(.action("early"))
            #expect(await reported.next() == .copy(text: "8:true"))
            pill.press()
            run.send(.action("collect"))
            #expect(await reported.next() == .copy(text: "9:true"))
            #expect(await reported.next() == .copy(text: "10:false"))
            run.send(.action("again"))
            #expect(await reported.next() == .copy(text: "8:true"))
            run.stop(.closed)
            #expect(pill.dismissals == 1)
            await ends(run)
            #expect(
                pill.messages == ["Importing…", "Importing 50%…", "Import failed", "Retrying…", "Retrying…"])
        }

        @Test(arguments: ["replacement-paged-list", "replacement-paged-grid"])
        func aPagedReplacementRetiresTheDetailActionButARefreshKeepsItsOwn(_ command: String) async throws {
            let run = try await stub(command)
            let palette = PaletteState()
            palette.noteVisible(true)
            palette.push(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            let (requests, report) = AsyncStream.makeStream(of: UUID.self)
            run.returnToLauncher = { action, _ in
                report.yield(action)
                return false
            }
            try run.launch()
            await renders(1, in: run)
            var iterator = requests.makeAsyncIterator()
            screen.perform("replace")
            let old = try #require(await iterator.next())
            #expect(screen.ui?.rows.map(\.id) == ["replacement"])
            #expect(!screen.ownsAction(old))
            screen.perform("refresh")
            let current = try #require(await iterator.next())
            #expect(screen.ownsAction(current))
            screen.close()
            await ends(run)
        }

        @Test func onlyTheLatestVisibleActionCanReturnToTheLauncher() async throws {
            let run = try await stub("navigation")
            let palette = PaletteState()
            palette.noteVisible(true)
            palette.push(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            let (requests, report) = AsyncStream.makeStream(of: UUID.self)
            run.returnToLauncher = { action, clearQuery in
                #expect(!clearQuery)
                report.yield(action)
                return false
            }
            try run.launch()
            await renders(1, in: run)
            var iterator = requests.makeAsyncIterator()
            screen.perform("return")
            let first = try #require(await iterator.next())
            #expect(screen.ownsAction(first))
            screen.perform("return")
            let second = try #require(await iterator.next())
            #expect(!screen.ownsAction(first))
            #expect(screen.ownsAction(second))
            palette.noteVisible(false)
            #expect(!screen.ownsAction(second))
            screen.paletteDidHide()
            palette.noteVisible(true)
            #expect(!screen.ownsAction(second))

            screen.perform("push")
            await renders(2, in: run)
            screen.perform("return")
            let pushed = try #require(await iterator.next())
            #expect(screen.ownsAction(pushed))
            try #require(run.navigate?("replacement", true) == true)
            await renders(3, in: run)
            #expect(!screen.ownsAction(pushed))
            screen.perform("return")
            let replacement = try #require(await iterator.next())
            #expect(screen.ownsAction(replacement))
            try #require(screen.pop())
            await renders(4, in: run)
            #expect(!screen.ownsAction(replacement))
            screen.perform("return")
            let last = try #require(await iterator.next())
            #expect(screen.ownsAction(last))
            palette.query = "new search"
            #expect(!screen.ownsAction(last))
            palette.query = ""
            #expect(!screen.ownsAction(last))
            screen.close()
            #expect(run.returnToLauncher == nil)
            await ends(run)
        }

        @Test func aBackgroundWorkerCannotReturnEvenWithAShownSurface() async throws {
            let run = session(
                running: try await stubExecutable(), command: "background-return", reason: .command)
            run.isShown = true
            run.returnToLauncher = { _, _ in
                Issue.record("A background worker reached the palette.")
                return true
            }
            try run.launch()
            await renders(1, in: run)
            #expect(run.ui == .detail(.init(markdown: "foreground-required")))
            run.stop(.closed)
            await ends(run)
        }

        @Test func returningFromAFormCannotDiscardANewerDraft() async throws {
            let run = try await stub("return-form")
            let palette = PaletteState()
            palette.noteVisible(true)
            palette.push(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            let (requests, report) = AsyncStream.makeStream(of: UUID.self)
            run.returnToLauncher = { action, clearQuery in
                #expect(clearQuery)
                report.yield(action)
                return false
            }
            try run.launch()
            await renders(1, in: run)
            let form = try #require(screen.form)
            form.set(.text("first"), for: "title")
            screen.submitForm()
            var iterator = requests.makeAsyncIterator()
            let submission = try #require(await iterator.next())
            #expect(screen.ownsAction(submission))
            #expect(!screen.ownsAction(UUID()))
            form.set(.text("second"), for: "title")
            #expect(!screen.ownsAction(submission))
            screen.close()
            await ends(run)
        }

        @Test func aWorkerExitReleasesItsStackAndAnOldScreenCannotRender() async throws {
            let run = try await stub("navigation")
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)
            screen.perform("push")
            await renders(2, in: run)
            screen.perform("push")
            await renders(3, in: run)
            #expect(run.ui == .detail(.init(markdown: "2")))
            #expect(screen.canGoBack)
            screen.perform("exit")
            await ends(run)
            #expect(try text(of: screen.ui).contains("This command stopped."))
            #expect(!screen.canGoBack)
            #expect(!screen.pop())
        }

        @Test func anInputSentBeforeLaunchFollowsStart() async throws {
            let (calls, call) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let session = try await stub("echo") { call.yield($0) }
            session.send(.rightClick(action: "early"))
            try session.launch()
            var iterator = calls.makeAsyncIterator()
            guard case .copy(let text)? = await iterator.next() else {
                Issue.record("the stub copied nothing")
                return
            }
            let event = try JSONDecoder().decode(ExtensionWire.Event.self, from: Data(text.utf8))
            #expect(event == ExtensionWire.Event(revision: 0, input: .rightClick(action: "early")))
        }

        @Test func aRenderAfterStopStillLands() async throws {
            let session = try await stub("farewell")
            try session.launch()
            await renders(1, in: session)
            session.stop(.closed)
            await renders(2, in: session)
            #expect(session.ui == .detail(ExtensionUI.Detail(markdown: "after stop")))
            await ends(session)
        }

        @Test func invalidationRejectsLateRendersAndHostCalls() async throws {
            var calls: [ExtensionWire.HostCall] = []
            let session = try await stub("invalidated", stopTimeout: .seconds(600)) { calls.append($0) }
            try session.launch()
            await renders(1, in: session)
            session.invalidate()
            await ends(session)
            #expect(session.revision == 1)
            #expect(calls.isEmpty)
        }

        @Test func aRunShownThenHiddenStopsAtItsTimeLimit() async throws {
            var calls: [ExtensionWire.HostCall] = []
            let session = try await stub("late", timeLimit: .zero) { calls.append($0) }
            session.isShown = true
            try session.launch()
            await renders(1, in: session)
            #expect(session.state == .running)
            #expect(calls.isEmpty)
            session.isShown = false
            await ends(session)
            #expect(calls == [.copy(text: "time-limit")])
        }

        @Test func aRunStopsAtItsTimeLimit() async throws {
            var calls: [ExtensionWire.HostCall] = []
            let session = try await stub("late", timeLimit: .zero) { calls.append($0) }
            try session.launch()
            await ends(session)
            #expect(calls == [.copy(text: "time-limit")])
        }

        @Test func inputsArriveWithTheRevisionTheUserSaw() async throws {
            let inputs: [ExtensionWire.Input] = [
                .search(text: "pa"), .select(item: "paris"), .select(item: nil), .action("open"),
                .submit(action: "save", values: ["name": .text("Ada"), "isPublic": .bool(true)])
            ]
            let (calls, call) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
            let session = try await stub("echo") { call.yield($0) }
            try session.launch()
            defer { session.invalidate() }
            await renders(1, in: session)
            var iterator = calls.makeAsyncIterator()
            for input in inputs {
                session.send(input)
                guard case .copy(let text)? = await iterator.next() else {
                    Issue.record("Missing echo for \(input)")
                    return
                }
                let event = try JSONDecoder().decode(ExtensionWire.Event.self, from: Data(text.utf8))
                #expect(event == ExtensionWire.Event(revision: 1, input: input))
            }
            session.stop(.closed)
            await ends(session)
        }

        @Test func aSessionsEndIsItsLastUIChange() async throws {
            let session = try await stub("idle")
            var states: [ExtensionSession.State] = []
            session.onUIChange = { [unowned session] _ in states.append(session.state) }
            try session.launch()
            await renders(1, in: session)
            session.stop(.closed)
            await ends(session)
            #expect(states == [.running, .gone])
        }

        @Test func aProcessThatIgnoresStopIsKilled() async throws {
            let session = try await stub("stubborn", stopTimeout: .milliseconds(300))
            try session.launch()
            await renders(1, in: session)
            session.stop(.closed)
            await ends(session)
            #expect(session.state == .gone)
        }

        @Test func aShownSessionOnlyIdlesAfterItIsHidden() async throws {
            var calls: [ExtensionWire.HostCall] = []
            let session = try await stub("late", idleDelay: .milliseconds(10)) { calls.append($0) }
            session.isShown = true
            try session.launch()
            await renders(1, in: session)
            #expect(session.state == .running)
            #expect(calls.isEmpty)
            session.isShown = false
            await ends(session)
            #expect(calls == [.copy(text: "idle")])
        }

        @Test func cancellingAWidgetDiscardsItsFinalFrame() async throws {
            let run = session(running: try await stubExecutable(), command: "late-widget", reason: .widget)
            var replies: [ExtensionUI.Widget?] = []
            run.onWidget = { replies.append($0) }
            try run.launch()
            run.invalidate()
            await ends(run)
            #expect(replies == [nil])
        }

        @Test(arguments: ["oversized-widget", "duplicate-widget"])
        func malformedWidgetFramesCannotPublishRows(_ command: String) async throws {
            let run = session(running: try await stubExecutable(), command: command, reason: .widget)
            var replies: [ExtensionUI.Widget?] = []
            run.onWidget = { replies.append($0) }
            try run.launch()
            await ends(run)
            #expect(replies == [nil])
            #expect(run.ui == nil)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func packedWidgetPublishesOnceAndReleasesItsWorker() async throws {
            let bundle = try ExtensionBundle.load(at: HelloBundle.url(), origin: .store)
            let command = try #require(bundle.manifest.commands.first { $0.name == "browse-tasks" })
            let interval = try #require(command.widget?.interval)
            let worker = session(running: bundle.executableURL, command: command.name, reason: .widget)
            let widget = ExtensionWidgetSession(bundle: bundle, interval: interval) {
                do {
                    try worker.launch()
                    return worker
                } catch {
                    Issue.record(error)
                    return nil
                }
            }
            widget.setVisible(true)
            await ends(worker)
            #expect(worker.ui == nil)
            #expect(widget.snapshot?.rows.map(\.title) == (1...6).map { "Sample Task \($0)" })
            #expect(widget.run == nil)
            #expect(!widget.failed)
            widget.setVisible(false)
        }

        // MARK: Against the packed hello

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func aViewCommandRendersAgainAfterAnEventAndEndsOnStop() async throws {
            let run = session(running: try HelloBundle.executable(), command: "greet")
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)
            #expect(try text(of: run.ui).contains("Waves: 0"))
            let shortcut = try #require(ExtensionActionShortcut(key: "g", modifiers: [.command, .shift]))
            let target = try #require(screen.target(for: [shortcut]))
            #expect(target.action.title == "Wave")
            screen.perform(target)
            await renders(2, in: run)
            #expect(try text(of: run.ui).contains("Waves: 1"))

            let more = try #require(screen.actions(at: 0).row.firstLeaf(where: { $0.title == "Wave Twice" }))
            screen.perform(.init(action: more, preview: nil))
            await renders(3, in: run)
            #expect(try text(of: run.ui).contains("Waves: 3"))
            palette.selection = 1
            #expect(screen.target(for: [shortcut]) == nil)

            screen.close()
            await ends(run)
            #expect(run.state == .gone)
        }

        @Test(
            .enabled(if: HelloBundle.isAvailable, HelloBundle.requirement),
            arguments: [("greet", "list"), ("symbols", "grid"), ("about", "detail"), ("compose", "form")])
        func helloShowsEveryType(_ command: String, _ type: String) async throws {
            let session = session(running: try HelloBundle.executable(), command: command)
            try session.launch()
            await renders(1, in: session)
            #expect(try text(of: session.ui).contains("\"type\":\"\(type)\""))
            session.stop(.closed)
            await ends(session)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func aSearchAndFilterTheExtensionHandlesRenderTheirResults() async throws {
            let run = session(running: try HelloBundle.executable(), command: "symbols")
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)
            #expect(screen.filterID == "all")

            palette.query = "moon"
            screen.queryChanged(to: palette.query)
            await renders(2, in: run)
            #expect(screen.ui?.rows.map(\.id) == ["moon"])

            screen.selectFilter("pictures")
            await renders(3, in: run)
            #expect(palette.query == "moon")
            #expect(screen.emptyState?.kind == .noMatches)
            screen.perform(try #require(screen.emptyState?.action).id)
            await renders(4, in: run)
            #expect(palette.query.isEmpty)
            #expect(screen.filterID == "pictures")
            #expect(screen.ui?.rows.map(\.id) == ["picture"])
            screen.close()
            await ends(run)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func aSubmittedFormRendersWhatWasEntered() async throws {
            let run = session(running: try HelloBundle.executable(), command: "compose")
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)
            let form = try #require(screen.form)
            form.set(.text("Ada"), for: "name")
            screen.submitForm()
            await renders(2, in: run)
            #expect(try text(of: screen.ui).contains("Ada"))
            #expect(screen.form == nil)
            screen.perform("again")
            await renders(3, in: run)
            #expect(screen.form?.text(of: "name") == "")
            screen.close()
            await ends(run)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func backRestoresTheOriginalQuerySelectionAndScrollInOneRun() async throws {
            let run = session(running: try HelloBundle.executable(), command: "browse-tasks")
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)

            palette.query = "Sample Task"
            palette.selection = try #require(
                screen.ui(matching: palette.query)?.rows.firstIndex { $0.id == "8" })
            screen.noteScroll(.item("5"), on: nil)
            screen.perform(try action("View Task", itemID: "8", in: screen.ui))
            await renders(2, in: run)
            let detailID = try #require(run.screen?.id)
            screen.noteScroll(.offset(54), on: run.screen?.token)
            screen.perform(try action("Edit Task", in: screen.ui))
            await renders(3, in: run)
            let editorID = try #require(run.screen?.id)
            #expect(palette.query.isEmpty)
            let editor = try #require(screen.form)
            editor.set(.text("Unsubmitted draft"), for: "title")
            screen.perform(try action("Preview Draft", in: screen.ui))
            await renders(4, in: run)
            #expect(try text(of: screen.ui).contains("Unsubmitted draft"))
            screen.perform(try action("Back to Editor", in: screen.ui))
            await renders(5, in: run)
            #expect(run.screen?.id == editorID)
            #expect(screen.form?.text(of: "title") == "Unsubmitted draft")
            try #require(screen.pop())
            await renders(6, in: run)
            #expect(run.screen?.id == detailID)
            #expect(screen.scrollToRestore == .offset(54))
            try #require(screen.pop())
            await renders(7, in: run)
            #expect(run.screen?.id == nil)
            #expect(run.state == .running)
            #expect(palette.query == "Sample Task")
            #expect(screen.ui(matching: palette.query)?.rows[palette.selection].id == "8")
            #expect(screen.scrollToRestore == .item("5"))
            #expect(!screen.pop())
            screen.close()
            await ends(run)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement), arguments: [false, true])
        func backUsesFreshRowsWhenTheSelectedRowMovesOrDisappears(_ removesSelected: Bool) async throws {
            let run = session(
                running: try HelloBundle.executable(), command: "browse-tasks",
                perform: { _ in .reply(.success(.bool(true))) })
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)
            palette.query = "Sample Task"
            let initialRows = try #require(screen.ui(matching: palette.query)?.rows)
            let originalIndex = try #require(initialRows.firstIndex { $0.id == "8" })
            palette.selection = originalIndex
            screen.perform(try action("View Task", itemID: "8", in: screen.ui))
            await renders(2, in: run)
            let detailID = try #require(run.screen?.id)

            if removesSelected {
                screen.perform(try action("Complete Task", in: screen.ui))
                await renders(3, in: run)
            } else {
                screen.perform(try action("Edit Task", in: screen.ui))
                await renders(3, in: run)
                screen.form?.set(.text("Sample Task Renamed"), for: "title")
                screen.submitForm()
                await renders(4, in: run)
                #expect(run.screen?.id != detailID)
                #expect(try text(of: screen.ui).contains("Sample Task Renamed"))
                try #require(screen.pop())
                await renders(5, in: run)
                #expect(run.screen?.id == detailID)
            }
            let revision = run.revision
            try #require(screen.pop())
            await renders(revision + 1, in: run)
            let rows = try #require(screen.ui(matching: palette.query)?.rows)
            if removesSelected {
                #expect(!rows.contains { $0.id == "8" })
                #expect(palette.selection == originalIndex)
            } else {
                #expect(palette.selection != originalIndex)
                #expect(rows[palette.selection].id == "8")
            }
            #expect(!screen.canGoBack)
            screen.close()
            await ends(run)
        }

        @Test(
            .enabled(if: HelloBundle.isAvailable, HelloBundle.requirement),
            arguments: [[], ["Sample Task 2"], ["Sample Task 2", "Sample Task"]])
        func aSuccessfulActionClearsOnlyTheQueryItStartedWith(_ edits: [String]) async throws {
            let (choices, presented) = AsyncStream.makeStream(of: (@MainActor (Bool) -> Void).self)
            var callbacks = choices.makeAsyncIterator()
            let run = session(
                running: try HelloBundle.executable(), command: "browse-tasks",
                perform: { call in
                    guard case .confirm = call else { return .reply(.success(nil)) }
                    return .interaction { choose in
                        presented.yield(choose)
                        return {}
                    }
                })
            let palette = PaletteState()
            palette.prepare(mode: .extensionCommand)
            let screen = ExtensionScreenSession(run: run, palette: palette)
            defer { screen.close() }
            try run.launch()
            await renders(1, in: run)
            palette.query = "Sample Task"
            let removedRowAction = try action("View Task", itemID: "8", in: screen.ui)
            screen.perform(try action("Complete Task", itemID: "8", in: screen.ui))
            let choose = try #require(await callbacks.next())
            for edit in edits { palette.query = edit }
            choose(true)
            await renders(2, in: run)
            screen.perform(removedRowAction)
            screen.perform(try action("View Task", itemID: "2", in: screen.ui))
            await renders(3, in: run)
            #expect(try text(of: screen.ui).contains("# Sample Task 2"))
            try #require(screen.pop())
            await renders(4, in: run)
            #expect(palette.query == edits.last ?? "")
            #expect(run.ui?.rows.contains { $0.id == "8" } == false)
            screen.close()
            await ends(run)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func aNoViewCommandFinishesOnceAndExits() async throws {
            var calls: [ExtensionWire.HostCall] = []
            var huds: [String?] = []
            let session = session(
                running: try HelloBundle.executable(), command: "copy-greeting", record: { calls.append($0) })
            session.onFinish = { huds.append($0) }
            try session.launch()
            await ends(session)
            #expect(session.state == .gone)
            #expect(calls == [.copy(text: "Hello from Tinycast!")])
            #expect(huds == ["Copied"])
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func aScheduledMenuBarRunRendersItsSnapshotAndStopsAtItsLimit() async throws {
            let session = session(
                running: try HelloBundle.executable(), command: "clock", reason: .schedule,
                timeLimit: .milliseconds(500))
            try session.launch()
            await renders(1, in: session)
            guard case .menuBar(let snapshot)? = session.ui else {
                Issue.record("clock rendered no menu bar")
                return
            }
            let items = snapshot.sections.flatMap(\.items)
            let actions = items.compactMap { item in
                if case .action(let id, _, _, _) = item.kind { id } else { nil }
            }
            #expect(actions == ["copy"])
            #expect(items.contains { if case .submenu = $0.kind { $0.title == "Format" } else { false } })
            await ends(session)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func automaticPowerChangesRefreshAnOpenMenuWithoutForegroundPrivileges() async throws {
            let bundle = try ExtensionBundle.load(at: HelloBundle.url(), origin: .store)
            let id = ExtensionCommandID(extensionID: bundle.id, command: "clock")
            let snapshots = ExtensionSnapshotStore(fileURL: scratch.url.appending(path: "snapshots.json"))
            let status = NSStatusItem()
            var runs: [ExtensionSession] = []
            let item = ExtensionStatusItemController(
                id: id, title: "Clock", bundle: bundle, snapshots: snapshots, status: status
            ) { reason, _, _ in
                if runs.last?.state == .running { return nil }
                let run = session(running: bundle.executableURL, command: id.command, reason: reason)
                do {
                    try run.launch()
                } catch {
                    Issue.record(error)
                    return nil
                }
                runs.append(run)
                return run
            }
            defer { item.remove() }
            let menu = try #require(status.menu)
            item.menuWillOpen(menu)
            let original = try #require(runs.last)
            await renders(1, in: original)
            item.refreshForPowerChange()
            let updated = try #require(runs.last)
            #expect(updated !== original)
            #expect(updated.start.reason == .schedule)
            await renders(1, in: updated)
            item.menuDidClose(menu)
            await ends(original)
            await ends(updated)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement), arguments: [false, true])
        func choosingTheAlternateAfterCloseStartsAFreshUserRun(_ copyFails: Bool) async throws {
            let bundle = try ExtensionBundle.load(at: HelloBundle.url(), origin: .store)
            let id = ExtensionCommandID(extensionID: bundle.id, command: "clock")
            let snapshots = ExtensionSnapshotStore(fileURL: scratch.url.appending(path: "snapshots.json"))
            let status = NSStatusItem()
            var runs: [ExtensionSession] = []
            var calls: [ExtensionWire.HostCall] = []
            var failures = 0
            let item = ExtensionStatusItemController(
                id: id, title: "Clock", bundle: bundle, snapshots: snapshots, status: status
            ) { reason, _, _ in
                let run = session(
                    running: bundle.executableURL, command: id.command, reason: reason,
                    perform: { call in
                        calls.append(call)
                        return .reply(copyFails ? .failure(.failure(message: "Copy failed.")) : .success(nil))
                    })
                run.onActionFailure = { failures += 1 }
                do {
                    try run.launch()
                } catch {
                    Issue.record("The packed clock failed to launch: \(error)")
                    return nil
                }
                runs.append(run)
                return run
            }
            defer { item.remove() }
            let menu = try #require(status.menu)
            item.menuWillOpen(menu)
            let initial = try #require(runs.last)
            await renders(1, in: initial)
            item.menuDidClose(menu)
            await ends(initial)
            item.menuNeedsUpdate(menu)
            let alternateIndex = menu.items.firstIndex(where: \.isAlternate)
            let alternate = try #require(alternateIndex)
            #expect(menu.items[alternate].keyEquivalentModifierMask == [.command, .option])
            menu.performActionForItem(at: alternate)
            let fresh = try #require(runs.last)
            #expect(fresh !== initial)
            #expect(fresh.start.reason == .user)
            await ends(fresh)
            #expect(calls == [.copy(text: Date.now.formatted(date: .long, time: .omitted))])
            #expect(failures == (copyFails ? 1 : 0))
        }

        // MARK: Helpers

        private func session(
            running executable: URL, command: String, reason: ExtensionWire.Start.Reason = .user,
            idleDelay: Duration = .seconds(30), stopTimeout: Duration = .seconds(5),
            timeLimit: Duration? = nil,
            presentToast: ExtensionHostCallRunner.ToastPresenter? = nil,
            perform: ExtensionSession.Perform? = nil,
            record: @escaping (ExtensionWire.HostCall) -> Void = { _ in }
        ) -> ExtensionSession {
            let start = ExtensionWire.Start(
                api: .current, command: command, reason: reason, preferences: [:], dataFolder: scratch.url,
                locale: "en-US", appearance: .dark)
            return ExtensionSession(
                extensionID: "hello", executable: executable, start: start, idleDelay: idleDelay,
                stopTimeout: stopTimeout, timeLimit: timeLimit, presentToast: presentToast,
                perform: perform ?? { call in
                    record(call)
                    return .reply(.success(nil))
                })
        }

        private func stub(
            _ mode: String, idleDelay: Duration = .seconds(30), stopTimeout: Duration = .seconds(5),
            timeLimit: Duration? = nil, record: @escaping (ExtensionWire.HostCall) -> Void = { _ in }
        ) async throws -> ExtensionSession {
            try await session(
                running: stubExecutable(), command: mode, idleDelay: idleDelay, stopTimeout: stopTimeout,
                timeLimit: timeLimit, record: record)
        }

        /// A session runs its executable with no arguments, so a launcher names the stub to `node`.
        private func stubExecutable() async throws -> URL {
            let stub = try await NodeScript(
                "Extensions/extension-session-stub.js", in: scratch, named: "extension-session-stub")
            let launcher = scratch.url.appending(path: "extension")
            try stub.writeLauncher(to: launcher)
            return launcher
        }

        private func renders(_ revision: Int, in session: ExtensionSession) async {
            for await current in Observations({ session.revision }) where current >= revision { break }
        }

        private func ends(_ session: ExtensionSession) async {
            for await state in Observations({ session.state }) where state == .gone { break }
        }

        private func text(of ui: ExtensionUI?) throws -> String {
            String(decoding: try JSONEncoder().encode(try #require(ui)), as: UTF8.self)
        }

        private func action(_ title: String, itemID: String? = nil, in ui: ExtensionUI?) throws -> String {
            let actions: [ExtensionUI.Action]
            switch ui {
            case .list(let list):
                actions = try #require(list.sections.lazy.flatMap(\.items).first { $0.id == itemID }).actions
            case .detail(let detail): actions = detail.actions
            case .form(let form): actions = form.actions
            default: actions = []
            }
            return try #require(actions.first { $0.title == title }).id
        }
    }
}

/// One pill at a time, as `HUDPresenter` shows them: a new one closes the last without a press.
@MainActor
private final class ToastPill {
    private(set) var messages: [String] = []
    private(set) var dismissals = 0
    private var shown: (id: Int, onDismiss: @MainActor (Bool) -> Void)?
    private var count = 0

    func present(
        _ toast: ExtensionWire.Toast, announce: Bool, onDismiss: @escaping @MainActor (Bool) -> Void
    ) -> ExtensionHostCallRunner.Dismiss {
        close(actionSelected: false)
        count += 1
        let id = count
        shown = (id, onDismiss)
        messages.append(toast.message)
        return { [weak self] in
            guard let self, shown?.id == id else { return }
            dismissals += 1
            close(actionSelected: false)
        }
    }

    func press() {
        close(actionSelected: true)
    }

    private func close(actionSelected: Bool) {
        let closed = shown
        shown = nil
        closed?.onDismiss(actionSelected)
    }
}
