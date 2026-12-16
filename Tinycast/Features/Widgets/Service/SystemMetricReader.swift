import Darwin
import Foundation

enum SystemMetricReader {
    @concurrent
    static func read(_ metrics: Set<LauncherWidget>) async -> WidgetCounters {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        return WidgetCounters(
            time: .now,
            cpu: metrics.contains(.cpu) ? cpu(host) : nil,
            memory: metrics.contains(.memory) ? memory(host) : nil,
            links: metrics.contains(.network) ? links() : nil)
    }

    private static func cpu(_ host: host_t) -> WidgetCounters.CPU? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks
        return .init(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }

    private static func memory(_ host: host_t) -> WidgetMetrics.Memory? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        var size: vm_size_t = 0
        guard status == KERN_SUCCESS, total > 0, host_page_size(host, &size) == KERN_SUCCESS else {
            return nil
        }
        let app = vm.internal_page_count - min(vm.purgeable_count, vm.internal_page_count)
        let pages = UInt64(app) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
        return .init(used: min(pages * UInt64(size), total), total: total)
    }

    private static func links() -> [UInt16: WidgetCounters.Link]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        let count = u_int(mib.count)
        var length = 0
        guard sysctl(&mib, count, nil, &length, nil, 0) == 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, count, &bytes, &length, nil, 0) == 0 else { return nil }
        return bytes.withUnsafeBytes { buffer in
            var result: [UInt16: WidgetCounters.Link] = [:]
            let header = MemoryLayout<if_msghdr2>.size
            var offset = 0
            while offset + header <= length {
                let message = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                let size = Int(message.ifm_msglen)
                guard size > 0, offset + size <= length else { return nil }
                defer { offset += size }
                guard Int32(message.ifm_type) == RTM_IFINFO2, size >= header + MemoryLayout<sockaddr_dl>.size
                else { continue }
                let address = buffer.loadUnaligned(fromByteOffset: offset + header, as: sockaddr_dl.self)
                // Count underlying links once, even when traffic also traverses a VPN.
                guard Int32(address.sdl_family) == AF_LINK, address.sdl_nlen >= 2,
                    address.sdl_data.0 == 101, address.sdl_data.1 == 110
                else { continue }
                result[message.ifm_index] = .init(
                    received: message.ifm_data.ifi_ibytes, sent: message.ifm_data.ifi_obytes)
            }
            return result
        }
    }
}
