import CryptoKit
import Darwin
import Foundation

nonisolated enum ExtensionProcessSystem {
    typealias Outcome = ExtensionWire.ProcessActionResult.Outcome

    private static let hostBundle = Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL

    struct Target: Sendable {
        let instance: ExtensionWire.ProcessInstance
        let executable: URL
        let auditToken: audit_token_t
    }

    enum Lookup: Sendable {
        case found(Target)
        case unavailable(Outcome)
    }

    @concurrent static func capture(_ pid: pid_t) async -> Lookup {
        guard pid > 1, pid != getpid() else { return .unavailable(.protected) }
        let user = getuid()
        guard user != 0, user == geteuid() else { return .unavailable(.protected) }
        guard let before = info(for: pid) else { return .unavailable(unavailable(errno)) }
        guard allowsControl(before, user: user) else { return .unavailable(.protected) }
        guard var token = auditToken(for: pid) else { return .unavailable(.unsupported) }

        let length = 4 * Int(MAXPATHLEN)
        let path = withUnsafeTemporaryAllocation(of: CChar.self, capacity: length) { buffer -> String? in
            guard proc_pidpath_audittoken(&token, buffer.baseAddress, UInt32(length)) > 0,
                let base = buffer.baseAddress
            else { return nil }
            return String(validatingCString: base)
        }
        guard let path, path.hasPrefix("/") else { return .unavailable(unavailable(errno)) }
        let executable = URL(filePath: path).resolvingSymlinksInPath().standardizedFileURL
        guard !isProtectedPath(executable.path), !executable.path.hasPrefix(hostBundle.path + "/") else {
            return .unavailable(.protected)
        }
        guard let after = info(for: pid), startTime(before) == startTime(after) else {
            return .unavailable(.stale)
        }
        guard allowsControl(after, user: user) else { return .unavailable(.protected) }
        let fingerprint = withUnsafeBytes(of: token) { Data(SHA256.hash(data: Data($0))) }
        let instance = ExtensionWire.ProcessInstance(
            pid: pid, startedAtMicroseconds: startTime(after), auditIdentity: fingerprint)
        return .found(Target(instance: instance, executable: executable, auditToken: token))
    }

    static func signal(_ target: Target, force: Bool) -> Outcome {
        var token = target.auditToken
        let result = proc_signal_with_audittoken(&token, force ? SIGKILL : SIGTERM)
        return result == 0 ? .requested : unavailable(result)
    }

    static func allowsControl(_ process: proc_bsdinfo, user: uid_t) -> Bool {
        process.pbi_ruid == user && process.pbi_uid == user && process.pbi_svuid == user
            && process.pbi_flags & UInt32(PROC_FLAG_SYSTEM | PROC_FLAG_INEXIT) == 0
    }

    private static func isProtectedPath(_ path: String) -> Bool {
        let systemRoots = ["/System/", "/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/"]
        return systemRoots.contains(where: path.hasPrefix)
    }

    private static func unavailable(_ error: Int32) -> Outcome {
        switch error {
        case ESRCH: .stale
        case EACCES, EPERM: .denied
        default: .unsupported
        }
    }

    private static func info(for pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private static func startTime(_ info: proc_bsdinfo) -> UInt64 {
        info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
    }

    private static func auditToken(for pid: pid_t) -> audit_token_t? {
        var port: mach_port_name_t = 0
        guard task_name_for_pid(mach_task_self_, pid, &port) == KERN_SUCCESS, port != 0 else { return nil }
        defer { mach_port_deallocate(mach_task_self_, port) }
        var token = audit_token_t()
        let capacity = MemoryLayout<audit_token_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let result = withUnsafeMutablePointer(to: &token) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(port, task_flavor_t(TASK_AUDIT_TOKEN), $0, &count)
            }
        }
        return result == KERN_SUCCESS && count == capacity ? token : nil
    }
}
