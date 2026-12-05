import AppKit

@MainActor
struct ExtensionProcessController {
    typealias Action = ExtensionWire.ProcessAction
    typealias Instance = ExtensionWire.ProcessInstance
    typealias Outcome = ExtensionWire.ProcessActionResult.Outcome
    typealias ActionResult = ExtensionWire.ProcessActionResult

    private nonisolated struct Relaunch: Sendable {
        let app: NSRunningApplication
        let url: URL
        let bundleID: String
        let executable: URL
        let manifest: URL
        let executableIdentity: LaunchedExecutable.Identity
        let manifestIdentity: LaunchedExecutable.Identity

        @concurrent static func capture(_ target: ExtensionProcessSystem.Target) async -> Self? {
            guard let app = NSRunningApplication(processIdentifier: target.instance.pid),
                !app.isTerminated, let bundleID = app.bundleIdentifier,
                let url = app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL,
                let executable = app.executableURL?.resolvingSymlinksInPath().standardizedFileURL,
                executable == target.executable, executable.path.hasPrefix(url.path + "/"),
                let executableIdentity = LaunchedExecutable.Identity(path: executable.path)
            else { return nil }
            let manifest = url.appending(path: "Contents/Info.plist", directoryHint: .notDirectory)
            guard let manifestIdentity = LaunchedExecutable.Identity(path: manifest.path) else { return nil }
            return Self(
                app: app, url: url, bundleID: bundleID, executable: executable, manifest: manifest,
                executableIdentity: executableIdentity, manifestIdentity: manifestIdentity)
        }

        @concurrent func bundleIsCurrent() async -> Bool {
            LaunchedExecutable.Identity(path: executable.path) == executableIdentity
                && LaunchedExecutable.Identity(path: manifest.path) == manifestIdentity
                && Bundle(url: url)?.bundleIdentifier == bundleID
        }

        @concurrent func matches(_ reopened: NSRunningApplication) async -> Bool {
            reopened != app && !reopened.isTerminated && reopened.bundleIdentifier == bundleID
                && reopened.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == url
                && reopened.executableURL?.resolvingSymlinksInPath().standardizedFileURL == executable
        }
    }

    private enum Plan {
        case ready(ExtensionProcessSystem.Target, Relaunch?)
        case unavailable(Outcome)
    }

    var protectedProcessIDs: () -> Set<pid_t> = { [] }
    var capture: @MainActor (pid_t) async -> ExtensionProcessSystem.Lookup = ExtensionProcessSystem.capture
    var signal: (ExtensionProcessSystem.Target, Bool) -> Outcome = ExtensionProcessSystem.signal
    var confirm: (_ title: String, _ targets: String, _ action: String) async -> Bool = { _, _, _ in false }

    func perform(_ action: Action, on requested: [Instance]) async throws -> [ActionResult]? {
        guard (1...8).contains(requested.count), Set(requested.map(\.pid)).count == requested.count,
            !action.relaunches || requested.count == 1
        else {
            throw ExtensionWire.HostCallError.failure(message: "Invalid process action targets.")
        }
        try Task.checkCancellation()
        var plans: [Plan] = []
        for instance in requested {
            plans.append(try await prepare(instance, relaunches: action.relaunches))
        }
        let names = plans.compactMap { plan -> String? in
            guard case .ready(let target, _) = plan else { return nil }
            let characters = target.executable.lastPathComponent.unicodeScalars.filter {
                !CharacterSet.controlCharacters.contains($0)
            }
            let name = String(String.UnicodeScalarView(characters.prefix(64)))
            return "\(name) (\(target.instance.pid))"
        }
        try Task.checkCancellation()
        if !names.isEmpty {
            let approved = await confirm(
                String(localized: "Allow this process action?"), names.joined(separator: "\n"), action.label)
            try Task.checkCancellation()
            guard approved else { return nil }
        }
        var results: [ActionResult] = []
        for (instance, plan) in zip(requested, plans) {
            let outcome = try await execute(plan, force: action.forcesTermination)
            results.append(ActionResult(instance: instance, outcome: outcome))
        }
        return results
    }

    private func isProtected(_ pid: pid_t) -> Bool {
        pid <= 1 || pid == getpid() || protectedProcessIDs().contains(pid)
    }

    private func prepare(_ instance: Instance, relaunches: Bool) async throws -> Plan {
        try Task.checkCancellation()
        guard !isProtected(instance.pid) else { return .unavailable(.protected) }
        guard instance.auditIdentity.count == 32 else { return .unavailable(.unsupported) }
        let lookup = await capture(instance.pid)
        try Task.checkCancellation()
        guard !isProtected(instance.pid) else { return .unavailable(.protected) }
        switch lookup {
        case .unavailable(let outcome):
            return .unavailable(outcome)
        case .found(let target):
            guard target.instance == instance else { return .unavailable(.stale) }
            guard relaunches else { return .ready(target, nil) }
            let relaunch = await Relaunch.capture(target)
            try Task.checkCancellation()
            guard !isProtected(instance.pid) else { return .unavailable(.protected) }
            guard let relaunch else { return .unavailable(.unsupported) }
            return .ready(target, relaunch)
        }
    }

    private func execute(_ plan: Plan, force: Bool) async throws -> Outcome {
        try Task.checkCancellation()
        switch plan {
        case .unavailable(let result):
            return result
        case .ready(let approved, let launch):
            switch try await prepare(approved.instance, relaunches: false) {
            case .unavailable(let outcome):
                return outcome
            case .ready(let current, _):
                guard current.executable == approved.executable else { return .stale }
            }
            if let launch {
                let bundleIsCurrent = await launch.bundleIsCurrent()
                try Task.checkCancellation()
                guard !isProtected(approved.instance.pid) else { return .protected }
                guard !launch.app.isTerminated else { return .stale }
                guard bundleIsCurrent else { return .launchFailed }
            }
            let outcome = signal(approved, force)
            guard outcome == .requested, let launch else { return outcome }
            return try await reopen(launch)
        }
    }

    private func reopen(_ launch: Relaunch) async throws -> Outcome {
        guard await AppLauncher.waitForExit(of: [launch.app]) else {
            try Task.checkCancellation()
            return .timedOut
        }
        let bundleIsCurrent = await launch.bundleIsCurrent()
        try Task.checkCancellation()
        guard bundleIsCurrent else { return .launchFailed }

        do {
            let app = try await AppLauncher.openNewInstance(at: launch.url)
            let matches = await launch.matches(app)
            try Task.checkCancellation()
            return matches ? .restarted : .launchFailed
        } catch {
            try Task.checkCancellation()
            return .launchFailed
        }
    }
}

nonisolated private extension ExtensionWire.ProcessAction {
    var relaunches: Bool { self == .restart || self == .forceRestart }
    var forcesTermination: Bool { self == .forceTerminate || self == .forceRestart }

    var label: String {
        switch self {
        case .terminate: String(localized: "Terminate")
        case .forceTerminate: String(localized: "Force Terminate")
        case .restart: String(localized: "Restart")
        case .forceRestart: String(localized: "Force Restart")
        }
    }
}
