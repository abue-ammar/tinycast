import Foundation
import Testing

@testable import Tinycast

extension CustomCommandTests {
    static let shellScriptSource = """
        #!/bin/bash

        # Required parameters:
        # @raycast.schemaVersion 1
        # @raycast.title Chrome CDP
        # @raycast.mode silent

        # Optional parameters:
        # @raycast.icon 📘
        # @raycast.needsConfirmation false

        CDP_PORT=9222
        # @raycast.mode fullOutput
        """

    static let appleScriptSource = """
        #!/usr/bin/osascript

        # @raycast.schemaVersion 1
        # @raycast.title Facebook
        # @raycast.mode fullOutput
        # @raycast.needsConfirmation true
        # @raycast.currentDirectoryPath ~/Sites
        # @raycast.argument1 { "type": "text", "placeholder": "Profile" }
        # @raycast.argument2 { "type": "text", "placeholder": "Tab", "optional": true }

        tell application id "com.vivaldi.Vivaldi"
        """

    @Test func aShellScriptsDirectivesBecomeItsCommand() throws {
        let command = try #require(
            RaycastScriptImport.command(
                at: URL(fileURLWithPath: "/Users/me/scripts/chrome cdp.sh"), source: Self.shellScriptSource))
        #expect(command.name == "Chrome CDP")
        #expect(command.command == #"/bin/bash '/Users/me/scripts/chrome cdp.sh' "$@""#)
        #expect(!command.showsOutput)
        #expect(!command.requiresConfirmation)
        #expect(command.workingDirectory == "/Users/me/scripts")
    }

    @Test func anAppleScriptsDirectivesBecomeItsCommand() throws {
        let command = try #require(
            RaycastScriptImport.command(
                at: URL(fileURLWithPath: "/tmp/facebook.applescript"), source: Self.appleScriptSource))
        #expect(command.command == #"/usr/bin/osascript '/tmp/facebook.applescript' "$@""#)
        #expect(command.showsOutput)
        #expect(command.requiresConfirmation)
        #expect(command.workingDirectory == "~/Sites")
        #expect(
            command.arguments == [
                CustomCommandArgument(name: "Profile"), CustomCommandArgument(name: "Tab", isOptional: true)
            ])
    }

    @Test(arguments: [
        ("/tmp/notes.txt", "# @raycast.title Notes\n"),
        ("/tmp/helper.sh", "#!/bin/bash\n# @raycast.schemaVersion 1\necho hi\n")
    ])
    func aFileWithoutAnInterpreterOrATitleIsNotAScriptCommand(_ path: String, _ source: String) {
        #expect(RaycastScriptImport.command(at: URL(fileURLWithPath: path), source: source) == nil)
    }

    @Test(arguments: [
        (
            "/tmp/x.js", "#!/usr/bin/env node\n// @raycast.title Node\n",
            #"/usr/bin/env node '/tmp/x.js' "$@""#
        ),
        (
            "/tmp/it's here.sh", "#!/bin/zsh\n# @raycast.title Quoted\n",
            #"/bin/zsh '/tmp/it'\''s here.sh' "$@""#
        )
    ])
    func theCommandRunsTheShebangOnThePathAsOneQuotedWord(
        _ path: String, _ source: String, _ expected: String
    ) {
        #expect(
            RaycastScriptImport.command(at: URL(fileURLWithPath: path), source: source)?.command == expected)
    }

    @Test func aFolderYieldsItsScriptCommandsInNameOrderAndNothingElse() throws {
        try writeScriptFolder()
        #expect(RaycastScriptImport.scan(directory: scratch.url).map(\.name) == ["First", "Second"])
    }

    @Test func aLinkedScriptImportsButADanglingOrFolderLinkDoesNot() throws {
        try writeScriptFolder()
        try linkScripts()
        #expect(RaycastScriptImport.scan(directory: scratch.url).map(\.name) == ["First", "Second", "Linked"])
    }

    /// Linked scripts keep the link's path, so the command follows whatever it points at.
    @Test func aLinkedScriptKeepsItsLinksPathAndRunsItsTarget() async throws {
        try writeScriptFolder()
        try linkScripts()
        let linked = try #require(
            RaycastScriptImport.scan(directory: scratch.url).first { $0.name == "Linked" })
        #expect(linked.command.contains(scratch.url.appending(path: "c-linked.sh").path))
        let result = await ShellCommandRunner.run(linked.command, workingDirectory: linked.workingDirectory)
        #expect(result.standardOutput == "linked-target-ran")
    }

    /// The whole run, through `"$@"`: an imported script reads its value as data, never as syntax.
    @Test func anImportedScriptReceivesItsArgumentAsOneInertWord() async throws {
        try write("#!/bin/bash\n# @raycast.title Echo\nprintf '%s' \"$1\"\n", to: "echo.sh")
        let imported = try #require(
            RaycastScriptImport.scan(directory: scratch.url).first { $0.name == "Echo" })
        let injected = injection("import")
        let result = await ShellCommandRunner.run(
            imported.command, arguments: [injected.value], workingDirectory: imported.workingDirectory)
        #expect(result.standardOutput == injected.value)
        #expect(!FileManager.default.fileExists(atPath: injected.marker.path))
    }

    private func writeScriptFolder() throws {
        try FileManager.default.createDirectory(
            at: scratch.url.appending(path: "nested"), withIntermediateDirectories: true)
        try write("#!/bin/bash\n# @raycast.title Second\n", to: "b-second.sh")
        try write("#!/bin/bash\n# @raycast.title First\n", to: "a-first.sh")
        try write("just notes\n", to: "plain.txt")
        try write("#!/bin/bash\n# @raycast.title Hidden\n", to: ".hidden.sh")
    }

    private func linkScripts() throws {
        let target = scratch.url.appending(path: "nested/linked.sh")
        try write(
            "#!/bin/bash\n# @raycast.title Linked\nprintf '%s' 'linked-target-ran'\n", to: "nested/linked.sh")
        let files = FileManager.default
        try files.createSymbolicLink(
            at: scratch.url.appending(path: "c-linked.sh"), withDestinationURL: target)
        try files.createSymbolicLink(
            at: scratch.url.appending(path: "d-dangling.sh"),
            withDestinationURL: scratch.url.appending(path: "missing.sh"))
        try files.createSymbolicLink(
            at: scratch.url.appending(path: "e-folder"),
            withDestinationURL: scratch.url.appending(path: "nested"))
    }

    private func write(_ text: String, to name: String) throws {
        try Data(text.utf8).write(to: scratch.url.appending(path: name))
    }

    /// A value carrying shell syntax that would create `marker` if a shell ever ran it as code.
    func injection(_ label: String) -> (value: String, marker: URL) {
        let marker = scratch.url.appending(path: "\(label)-should-not-exist")
        return ("; touch \(marker.path)", marker)
    }
}
