import Foundation
import Testing

@testable import Tinycast

extension CustomCommandsSuite.CustomCommandTests {
    // MARK: - One-shot runs

    @Test func aZeroExitReportsSuccess() async {
        #expect(await ShellCommandRunner.run("/usr/bin/true").succeeded)
    }

    @Test func aCommandStartsInTheUsersHomeDirectory() async {
        #expect(await ShellCommandRunner.run(#"test "$PWD" = "$HOME""#).succeeded)
    }

    @Test func theTinycastMarkerIsExportedSoAShellConfigCanDetectUs() async {
        #expect(await ShellCommandRunner.run(#"test "$TINYCAST" = 1"#).succeeded)
    }

    @Test func aNonZeroExitReportsItsStatusAndStandardError() async {
        let result = await ShellCommandRunner.run("printf 'expected failure' >&2; exit 7")
        #expect(result.termination == .exited(status: 7))
        #expect(result.standardError == "expected failure")
    }

    @Test(
        arguments: [
            ("echo first; echo 'all done'", "all done"),
            (#"printf 'only line\n\n\n'"#, "only line"),
            ("true", nil)
        ] as [(String, String?)])
    func theReportShowsTheLastNonblankLine(_ command: String, _ expected: String?) async {
        #expect(await ShellCommandRunner.run(command).lastOutputLine == expected)
    }

    // MARK: - Streaming

    @Test func aStreamedRunReportsWhatItPrintedAndACleanExit() async throws {
        let run = await Self.collect(ShellCommandRunner.stream("echo captured"))
        #expect(run.log.contains("captured"))
        #expect(try #require(run.result).succeeded)
    }

    /// The reported bug: brew writes `==>` to stderr, which must not reorder.
    @Test func bothStreamsKeepTheOrderTheyWereWrittenIn() async throws {
        let run = await Self.collect(
            ShellCommandRunner.stream(#"printf 'one\n'; printf 'two\n' >&2; printf 'three\n'"#))
        let one = try #require(run.log.range(of: "one")?.lowerBound)
        let two = try #require(run.log.range(of: "two")?.lowerBound)
        let three = try #require(run.log.range(of: "three")?.lowerBound)
        #expect(one < two)
        #expect(two < three)
    }

    /// A pipe would block-buffer this and deliver it all at exit; a pty must not.
    @Test func outputArrivesWhileTheCommandIsStillRunning() async throws {
        let gate = try Gate(in: scratch.url)
        let session = ShellCommandRunner.stream("echo first; \(gate.wait); echo second")
        var log = ""
        for await event in session.events {
            guard case .output(let text) = event else { continue }
            if log.isEmpty {
                #expect(text.contains("first"))
                try gate.release()
            }
            log += text
        }
        #expect(log.contains("second"))
    }

    /// A picker's last line ends without a newline, and the command then waits on its answer.
    @Test func aPromptThatEndsNoLineIsShownWhileTheCommandWaits() async throws {
        let gate = try Gate(in: scratch.url)
        let session = ShellCommandRunner.stream("printf 'Continue? [y/N] '; \(gate.wait)")
        var shown = false
        for await event in session.events {
            guard case .output(let text) = event, !shown, text.contains("Continue?") else { continue }
            shown = true
            try gate.release()
        }
        #expect(shown)
    }

    /// `é` split across reads: the text before it flushes, its lone lead byte waits for the rest.
    @Test func theDecoderFlushesUpToASplitCharacterAndThenTheWholeCharacter() {
        var decoder = ShellCommandRunner.TerminalTextDecoder()
        decoder.append([0x63, 0x61, 0x66, 0xC3], count: 4)
        #expect(decoder.canFlush)
        #expect(decoder.take(force: true) == "caf")
        #expect(!decoder.canFlush)
        decoder.append([0xA9], count: 1)
        #expect(decoder.take(force: true) == "\u{e9}")
    }

    @Test func aCharacterSplitAcrossWritesArrivesWholeAndUncorrupted() async throws {
        let gate = try Gate(in: scratch.url)
        let session = ShellCommandRunner.stream(#"printf 'caf\303'; \#(gate.wait); printf '\251\n'"#)
        var chunks: [String] = []
        for await event in session.events {
            guard case .output(let text) = event else { continue }
            if chunks.isEmpty { try gate.release() }
            chunks.append(text)
        }
        #expect(chunks.first == "caf")
        #expect(chunks.joined() == "caf\u{e9}\r\n")
    }

    @Test func colourEscapesReachTheWindowByteForByte() async {
        let log = await Self.transcript(ShellCommandRunner.stream(#"printf '\033[1;31mred\033[0m plain\n'"#))
        #expect(log == "\u{1B}[1;31mred\u{1B}[0m plain\r\n")
    }

    @Test func progressFramesArriveInOrderNoneLostOrDoubled() async throws {
        let gate = try Gate(in: scratch.url)
        let session = ShellCommandRunner.stream(
            "for i in 1 2 3; do printf '\\r%d%%' $i; \(gate.wait); done; echo")
        defer { session.stop() }
        var log = ""
        for await event in session.events {
            guard case .output(let text) = event else { continue }
            log += text
            if log.hasSuffix("%") { try gate.release() }
        }
        #expect(log == "\r1%\r2%\r3%\r\n")
    }

    @Test func largeOutputArrivesComplete() async {
        let run = await Self.collect(
            ShellCommandRunner.stream(#"head -c 200000 /dev/zero | tr '\0' x; printf '\n'; seq 20000"#))
        let lines = run.log.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 20001)
        #expect(lines.first?.count == 200_000)
        #expect(lines.last == "20000")
    }

    @Test func stopEndsACommandWaitingAtAPromptWithinTheGracePeriod() async throws {
        let gate = try Gate(in: scratch.url)
        defer { withExtendedLifetime(gate) {} }
        let session = ShellCommandRunner.stream("printf 'Continue? '; \(gate.wait)")
        let (termination, duration) = await Self.stopAtPrompt(session)
        #expect(termination == .stopped)
        let elapsed = try #require(duration)
        #expect(elapsed < .seconds(1.5))
    }

    // Measure shell shutdown without waiting for other tests on the main actor.
    @concurrent private static func stopAtPrompt(
        _ session: ShellCommandSession
    ) async -> (ShellCommandTermination?, Duration?) {
        var stoppedAt: ContinuousClock.Instant?
        for await event in session.events {
            switch event {
            case .output(let text):
                guard stoppedAt == nil, text.contains("Continue?") else { continue }
                stoppedAt = .now
                session.stop()
            case .finished(let finished):
                return (finished.termination, stoppedAt?.duration(to: .now))
            }
        }
        return (nil, nil)
    }

    @Test func aStreamedRunReportsItsExitStatus() async {
        let run = await Self.collect(ShellCommandRunner.stream("exit 7"))
        #expect(run.result?.termination == .exited(status: 7))
    }

    @Test func aMultibyteCharacterIsNeverSplitIntoAReplacementCharacter() async {
        let text = "h\u{e9}llo w\u{f6}rld \u{2014} \u{fc}n\u{ef}code"
        let run = await Self.collect(ShellCommandRunner.stream("printf '\(text)\\n'"))
        #expect(run.log.contains(text))
        #expect(!run.log.contains("\u{FFFD}"))
    }

    @Test func stoppingKillsTheWholeCommandTreeAndSaysItStopped() async throws {
        let gate = try Gate(in: scratch.url)
        defer { withExtendedLifetime(gate) {} }
        let reader = "/bin/cat '\(gate.path)'"
        let session = ShellCommandRunner.stream("\(reader) & first=$!; \(reader) & print $first $!; wait")
        var output = ""
        var result: ShellCommandResult?
        defer { if result == nil { session.stop() } }
        for await event in session.events {
            switch event {
            case .output(let text):
                output += text
                if text.contains(where: \.isNewline) { session.stop() }
            case .finished(let finished): result = finished
            }
        }
        #expect(result?.termination == .stopped)
        let children = output.split(whereSeparator: \.isWhitespace).compactMap { pid_t($0) }
        try #require(children.count == 2)
        for pid in children {
            #expect(kill(pid, 0) == -1 && errno == ESRCH)
        }
    }

    // MARK: - Working directory

    @Test(arguments: [(nil, home), ("/usr/lib", "/usr/lib"), ("~/", home)] as [(String?, String)])
    func aCommandRunsInTheFolderItNamesOrHome(_ folder: String?, _ expected: String) async {
        let run = await Self.collect(ShellCommandRunner.stream("pwd", workingDirectory: folder))
        #expect(run.log.hasSuffix(expected))
    }

    /// Silently running somewhere else would be worse than not running at all.
    @Test func aFolderThatHasGoneIsReportedNotIgnored() async throws {
        let run = await Self.collect(
            ShellCommandRunner.stream("pwd", workingDirectory: "/nope/does/not/exist"))
        let result = try #require(run.result)
        let reason = try #require(Self.launchFailure(result.termination))
        #expect(reason.contains("no longer exists"))
    }

    @Test func aFileIsNotAcceptedAsAWorkingFolder() async {
        let result = await ShellCommandRunner.run("pwd", workingDirectory: "/etc/hosts")
        #expect(Self.launchFailure(result.termination) != nil)
    }

    // MARK: - Arguments

    @Test func valuesArriveAsPositionalParameters() async {
        let run = await Self.collect(
            ShellCommandRunner.stream(#"test "$1" = alpha && test "$2" = beta"#, arguments: ["alpha", "beta"])
        )
        #expect(run.result?.succeeded == true)
    }

    /// The whole reason values are passed positionally: shell syntax in one is inert.
    @Test func aValueCarryingShellSyntaxIsDataNotCode() async {
        let injected = injection("argument")
        let run = await Self.collect(
            ShellCommandRunner.stream(#"printf '%s\n' "$1""#, arguments: [injected.value]))
        #expect(run.log.contains(injected.value))
        #expect(!FileManager.default.fileExists(atPath: injected.marker.path))
    }

    // MARK: - Another interpreter

    /// The same text means `x` to zsh; only bash itself answers `y`.
    @Test func aShebangLinePicksTheInterpreterThatRunsTheText() async {
        let result = await ShellCommandRunner.run("#!/bin/bash\na=(x y)\nprintf '%s' \"${a[1]}\"")
        #expect(result.standardOutput == "y")
    }

    @Test func aShebangScriptReadsItsValueAsDataAndItsFileIsGoneOnceItExits() async throws {
        let injected = injection("script")
        let result = await ShellCommandRunner.run(
            "#!/bin/sh\nprintf '%s\\n' \"$0\" \"$1\"", arguments: [injected.value])
        let lines = try #require(result.standardOutput).split(separator: "\n").map(String.init)
        try #require(lines.count == 2)
        #expect(lines[1] == injected.value)
        #expect(!FileManager.default.fileExists(atPath: injected.marker.path))
        #expect(!FileManager.default.fileExists(atPath: lines[0]))
    }

    @Test func aShebangScriptStreamsUnderThePtyToo() async {
        let run = await Self.collect(ShellCommandRunner.stream("#!/bin/bash\nprintf '%s\\n' \"$BASH\""))
        #expect(run.log.contains("/bin/bash"))
        #expect(run.result?.succeeded == true)
    }

    @Test func aMissingInterpreterIsNamedInTheFailure() async {
        let result = await ShellCommandRunner.run("#!/nope/bash\ntrue")
        #expect(result.termination == .exited(status: 127))
        #expect(result.standardError?.contains("/nope/bash") == true)
    }

    /// The reported symptom: without the shell environment, an alias only in `.zshrc` is unknown.
    @Test func anUnknownCommandExits127WithoutTheShellEnvironment() async {
        #expect(await ShellCommandRunner.run("tinycast_probe").termination == .exited(status: 127))
    }

    // MARK: - Helpers

    nonisolated static let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// A named pipe a command blocks on until the test writes a line; held open, so no `open` waits.
    struct Gate {
        let path: String
        private let handle: FileHandle

        init(in directory: URL) throws {
            path = directory.appending(path: "gate-\(UUID().uuidString)").path
            guard mkfifo(path, 0o600) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let descriptor = open(path, O_RDWR | O_CLOEXEC)
            guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        }

        var wait: String { "read -r line < '\(path)'" }

        func release() throws {
            try handle.write(contentsOf: Data("go\n".utf8))
        }
    }

    /// A pty ends every line with CR LF, never part of the thing under test.
    static func collect(_ session: ShellCommandSession) async -> (log: String, result: ShellCommandResult?) {
        var log = ""
        var result: ShellCommandResult?
        for await event in session.events {
            switch event {
            case .output(let text): log += text
            case .finished(let value): result = value
            }
        }
        return (
            log.replacingOccurrences(of: "\r", with: "").trimmingCharacters(in: .whitespacesAndNewlines),
            result
        )
    }

    static func transcript(_ session: ShellCommandSession) async -> String {
        var log = ""
        for await event in session.events {
            if case .output(let text) = event { log += text }
        }
        return log
    }

    static func launchFailure(_ termination: ShellCommandTermination) -> String? {
        guard case .launchFailed(let reason) = termination else { return nil }
        return reason
    }
}
