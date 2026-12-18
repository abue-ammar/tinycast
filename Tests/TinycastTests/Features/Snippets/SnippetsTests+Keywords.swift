import AppKit
import Testing

@testable import Tinycast

extension SnippetsTests {
    @Test(arguments: [
        ("abc", "/tmp/long.md", 1_000.0),
        ("!DuP", "/tmp/a-duplicate.md", 1_001.0)
    ])
    func keywordPrefersLongestSuffixAndBreaksTiesByStablePath(
        _ text: String, _ path: String, _ timestamp: Double
    ) throws {
        var matcher = Self.matcher()
        let result = matcher.process(.text(text), at: Date(timeIntervalSince1970: timestamp))
        let match = try #require(result)
        #expect(match.snippetID == path)
    }

    @Test func keywordTrimsTheTriggerAndExcludesOversizedEntries() {
        var matcher = Self.matcher()
        let match = matcher.process(.text("!trim"), at: Date(timeIntervalSince1970: 1_001.5))
        #expect(match == .init(snippetID: "/tmp/trimmed.md", keyword: "!trim", deletionCount: 5))
        #expect(!matcher.keywords.contains { $0.snippetID == "/tmp/too-long.md" })
    }

    @Test func syntheticKeyDoesNotChangeThePendingKeywordBuffer() {
        var matcher = Self.matcher()
        let synthetic = SnippetKeywordPolicy.classifyInput(
            text: "p", isSynthetic: true, secureEventInputEnabled: false, isFlagsChanged: false,
            isKeyDown: true, hasCommandOrControl: false, isResetKey: false, isDeleteBackward: false)
        #expect(synthetic == .ignored)

        _ = matcher.process(.text("!du"), at: Date(timeIntervalSince1970: 1_002))
        _ = matcher.process(synthetic, at: Date(timeIntervalSince1970: 1_002.5))
        let match = matcher.process(.text("p"), at: Date(timeIntervalSince1970: 1_003))
        #expect(match?.snippetID == "/tmp/a-duplicate.md")
    }

    @Test(arguments: [(true, false), (false, true)])
    func secureInputAndCommandOrControlResetTheBuffer(_ secure: Bool, _ commandOrControl: Bool) {
        let input = SnippetKeywordPolicy.classifyInput(
            text: "x", isSynthetic: false, secureEventInputEnabled: secure, isFlagsChanged: false,
            isKeyDown: true, hasCommandOrControl: commandOrControl, isResetKey: false, isDeleteBackward: false
        )
        #expect(input == .reset)
    }

    @Test func aModifierFlagTransitionKeepsThePrefixOfAModifiedKeyword() {
        var matcher = SnippetKeywordPolicy(keywords: [.init(snippetID: "/tmp/notes.md", value: "!notes")])
        let transition = SnippetKeywordPolicy.classifyInput(
            text: nil, isSynthetic: false, secureEventInputEnabled: false, isFlagsChanged: true,
            isKeyDown: false, hasCommandOrControl: false, isResetKey: false, isDeleteBackward: false)
        #expect(transition == .ignored)

        _ = matcher.process(.text("!"), at: Date(timeIntervalSince1970: 1_010))
        _ = matcher.process(transition, at: Date(timeIntervalSince1970: 1_010.1))
        let match = matcher.process(.text("notes"), at: Date(timeIntervalSince1970: 1_010.2))
        #expect(match?.snippetID == "/tmp/notes.md")
    }

    @Test func inactivityDiscardsThePriorPrefix() {
        var matcher = Self.matcher()
        _ = matcher.process(.text("a"), at: Date(timeIntervalSince1970: 1_040))
        let match = matcher.process(.text("bc"), at: Date(timeIntervalSince1970: 1_056))
        #expect(match?.snippetID == "/tmp/short.md")
    }

    @Test func deletingBackwardRemovesTheLastBufferedCharacter() {
        var matcher = Self.matcher()
        _ = matcher.process(.text("!dux"), at: Date(timeIntervalSince1970: 1_060))
        _ = matcher.process(.deleteBackward, at: Date(timeIntervalSince1970: 1_061))
        let match = matcher.process(.text("p"), at: Date(timeIntervalSince1970: 1_062))
        #expect(match?.snippetID == "/tmp/a-duplicate.md")
    }

    @Test func bufferIsCappedAndAnExplicitResetClearsIt() {
        var matcher = Self.matcher()
        let cap = SnippetKeywordPolicy.maximumBufferLength
        _ = matcher.process(
            .text(String(repeating: "x", count: cap + 20)), at: Date(timeIntervalSince1970: 1_070))
        #expect(matcher.buffer.count == cap)
        _ = matcher.process(.reset, at: Date(timeIntervalSince1970: 1_071))
        #expect(matcher.buffer.isEmpty)
    }

    typealias Lifecycle = SnippetKeywordLifecyclePolicy

    @Test(arguments: [
        (false, true, true, Lifecycle.TapState.absent, Lifecycle.Decision(status: .off, tapAction: .none)),
        (false, true, true, .active, .init(status: .off, tapAction: .tearDown)),
        (true, true, false, .absent, .init(status: .needsAccessibility, tapAction: .none)),
        (true, true, true, .absent, .init(status: .needsAccessibility, tapAction: .install)),
        (true, true, true, .active, .init(status: .active, tapAction: .none)),
        (true, true, false, .active, .init(status: .needsAccessibility, tapAction: .tearDown)),
        (true, true, true, .disabled, .init(status: .needsAccessibility, tapAction: .reenable)),
        (true, false, true, .active, .init(status: .needsAccessibility, tapAction: .tearDown))
    ])
    func tapLifecycleFollowsConsentSessionAndPermission(
        _ requested: Bool, _ active: Bool, _ granted: Bool, _ tap: Lifecycle.TapState,
        _ expected: Lifecycle.Decision
    ) {
        #expect(
            Lifecycle.decide(
                isRequested: requested, isSessionActive: active, hasAccessibility: granted, tapState: tap
            ) == expected)
    }

    @Test func immediateReenableRequiresAFreshTap() {
        let off = Lifecycle.decide(
            isRequested: false, isSessionActive: true, hasAccessibility: true, tapState: .active)
        #expect(off == .init(status: .off, tapAction: .tearDown))
        let on = Lifecycle.decide(
            isRequested: true, isSessionActive: true, hasAccessibility: true, tapState: .absent)
        #expect(on == .init(status: .needsAccessibility, tapAction: .install))
    }

    @Test func listenerRetriesFailedInstallationAndRepeatedStartReusesTheTap() {
        let fixture = ListenerFixture(trusted: false)
        fixture.tap.installFailuresRemaining = 1
        fixture.start()
        #expect(fixture.listener.status == .needsAccessibility)
        #expect(fixture.tap.installCount == 0)

        fixture.trusted = true
        fixture.listener.healthCheck()
        #expect(fixture.listener.status == .needsAccessibility)
        #expect(fixture.tap.installCount == 1)
        #expect(fixture.tap.state == .absent)

        fixture.listener.healthCheck()
        #expect(fixture.listener.status == .active)
        #expect(fixture.tap.installCount == 2)
        #expect(fixture.tap.state == .active)

        fixture.start()
        #expect(fixture.listener.status == .active)
        #expect(fixture.tap.installCount == 2)
    }

    @Test func disablingTheTapRecoversInPlaceOrReinstallsOnFailure() {
        let fixture = ListenerFixture()
        fixture.tap.installFailuresRemaining = 1
        fixture.start()
        fixture.listener.healthCheck()

        fixture.tap.state = .disabled
        fixture.listener.healthCheck()
        #expect(fixture.listener.status == .active)
        #expect(fixture.tap.reenableCount == 1)
        #expect(fixture.tap.state == .active)

        fixture.tap.reenableSucceeds = false
        fixture.tap.state = .disabled
        fixture.listener.healthCheck()
        #expect(fixture.listener.status == .active)
        #expect(fixture.tap.tearDownCount >= 1)
        #expect(fixture.tap.installCount == 3)
    }

    @Test func revokingPermissionRemovesTheTapAndRegrantingRestoresIt() {
        let fixture = ListenerFixture()
        fixture.start()
        fixture.trusted = false
        fixture.listener.healthCheck()
        #expect(fixture.listener.status == .needsAccessibility)
        #expect(fixture.tap.state == .absent)

        fixture.trusted = true
        fixture.listener.healthCheck()
        #expect(fixture.listener.status == .active)
        #expect(fixture.tap.state == .active)
    }

    @Test func onlyFreshKeywordsExpandAfterGrantAndRegrant() async throws {
        let fixture = ListenerFixture(trusted: false)
        fixture.loadKeyword()
        var matches = 0
        fixture.start { matches += 1 }
        defer { fixture.listener.stop() }
        fixture.type("#test")
        fixture.trusted = true
        fixture.listener.healthCheck()
        fixture.type("#test")
        await fixture.listener.matchTask?.value
        #expect(matches == 1)

        fixture.type("#test")
        let pending = try #require(fixture.listener.matchTask)
        fixture.trusted = false
        fixture.listener.healthCheck()
        fixture.trusted = true
        fixture.listener.healthCheck()
        await pending.value
        #expect(matches == 1)

        fixture.type("#test")
        await fixture.listener.matchTask?.value
        #expect(matches == 2)
    }

    @Test func revocationCancelsAKeywordAlreadyInTheDeliveryQueue() async {
        let fixture = ListenerFixture()
        fixture.loadKeyword()
        let queue = DeliveryQueue()
        let gate = AsyncStream<Void>.makeStream()
        queue.enqueue(isAutomatic: false) {
            var iterator = gate.stream.makeAsyncIterator()
            _ = await iterator.next()
        }
        var queued = false
        var delivered = false
        fixture.listener.start(
            cancelExpansion: { queue.cancelAutomatic() },
            onMatch: { _, _, _, _ in
                queued = true
                queue.enqueue(isAutomatic: true) { delivered = true }
            })
        defer { fixture.listener.stop() }
        fixture.type("#test")
        await fixture.listener.matchTask?.value
        #expect(queued)
        fixture.trusted = false
        fixture.listener.healthCheck()
        fixture.trusted = true
        fixture.listener.healthCheck()
        gate.continuation.finish()
        await queue.drain()
        #expect(!delivered)
    }

    @Test func stopRemovesTheTapEvenImmediatelyAfterStart() {
        let fixture = ListenerFixture()
        fixture.start()
        fixture.listener.stop()
        #expect(fixture.listener.status == .off)
        #expect(fixture.tap.state == .absent)

        fixture.start()
        fixture.listener.stop()
        #expect(fixture.listener.status == .off)
        #expect(fixture.tap.state == .absent)
    }

    @Test func onlyRealInputOutsideThePromptInvalidatesPendingDelivery() {
        let fixture = ListenerFixture()
        fixture.start()
        fixture.type("x")
        fixture.type("x", tag: 123)
        #expect(fixture.activityCount == 1)

        fixture.listener.isPromptingForArguments = true
        fixture.type("abcd\r")
        fixture.listener.userActivity()
        #expect(fixture.activityCount == 1)

        fixture.listener.isPromptingForArguments = false
        fixture.listener.userActivity()
        #expect(fixture.activityCount == 2)
    }

    @Test func keywordCallbackRunsAfterTheTriggeringEventReturns() async {
        let fixture = ListenerFixture()
        fixture.loadKeyword()
        await confirmation { delivered in
            var matches = 0
            fixture.start {
                matches += 1; delivered()
            }
            fixture.type("#test")
            #expect(matches == 0)
            await Task {}.value
            #expect(matches == 1)
        }
    }

    enum PendingMatch: Sendable { case activity, prompt }

    @Test(arguments: [PendingMatch.activity, .prompt])
    func activityCancelsQueuedExpansionAndPromptInputCannotStartOne(_ scenario: PendingMatch) async {
        let fixture = ListenerFixture()
        fixture.loadKeyword()
        await confirmation(expectedCount: 0) { delivered in
            fixture.start { delivered() }
            switch scenario {
            case .activity:
                fixture.type("#test")
                fixture.listener.userActivity()
            case .prompt:
                fixture.listener.isPromptingForArguments = true
                fixture.type("#test")
                fixture.listener.isPromptingForArguments = false
            }
            await Task {}.value
        }
    }

    private static func matcher() -> SnippetKeywordPolicy {
        SnippetKeywordPolicy(keywords: [
            .init(snippetID: "/tmp/short.md", value: "bc"),
            .init(snippetID: "/tmp/long.md", value: "abc"),
            .init(snippetID: "/tmp/z-duplicate.md", value: "!dup"),
            .init(snippetID: "/tmp/a-duplicate.md", value: "!DUP"),
            .init(snippetID: "/tmp/trimmed.md", value: "  !trim  "),
            .init(
                snippetID: "/tmp/too-long.md",
                value: String(repeating: "x", count: SnippetKeywordPolicy.maximumBufferLength + 1))
        ])
    }

    @MainActor
    private final class ListenerFixture {
        var trusted: Bool
        let tap = Tap()
        private(set) var activityCount = 0
        lazy var listener = SnippetKeywordListener(
            tapController: tap, accessibilityTrusted: { [weak self] in self?.trusted == true },
            secureEventInputEnabled: { false }, now: { Date(timeIntervalSince1970: 1_000) },
            syntheticEventTag: 123, logsTapFailures: false)

        init(trusted: Bool = true) { self.trusted = trusted }

        func loadKeyword() {
            // A match reads NSApp.keyWindow even when SwiftPM runs this test without an app host.
            _ = NSApplication.shared
            listener.update([
                SnippetsTests.record(
                    "/tmp/argument-listener.md", "{argument}", name: "Test", keyword: "#test")
            ])
        }

        func start(onMatch: @escaping () -> Void = {}) {
            listener.start(
                cancelExpansion: { [weak self] in self?.activityCount += 1 },
                onMatch: { _, _, _, _ in onMatch() })
        }

        func type(_ text: String, tag: Int64 = 0) {
            for character in text {
                listener.processEvent(
                    typeRaw: CGEventType.keyDown.rawValue, keyCode: 0, flagsRaw: 0, text: String(character),
                    eventUserData: tag, secureEventInputEnabled: false)
            }
        }
    }

    @MainActor
    private final class Tap: SnippetKeywordTapControlling {
        var state: Lifecycle.TapState = .absent
        var installFailuresRemaining = 0
        var reenableSucceeds = true
        private(set) var installCount = 0
        private(set) var reenableCount = 0
        private(set) var tearDownCount = 0

        func install(listener: SnippetKeywordListener) -> Bool {
            installCount += 1
            if installFailuresRemaining > 0 {
                installFailuresRemaining -= 1
                return false
            }
            state = .active
            return true
        }

        func reenable() -> Bool {
            reenableCount += 1
            if reenableSucceeds { state = .active }
            return reenableSucceeds
        }

        func tearDown() {
            tearDownCount += 1
            state = .absent
        }
    }
}
