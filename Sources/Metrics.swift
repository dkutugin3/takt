import Foundation
import Darwin
import IOKit

struct CPUTicks {
    let user, system, idle, nice: UInt32

    func usage(since last: CPUTicks) -> Double? {
        // Mach exposes four independent wrapping counters.
        let busy = UInt64(user &- last.user) + UInt64(system &- last.system) + UInt64(nice &- last.nice)
        let all = busy + UInt64(idle &- last.idle)
        return all == 0 ? nil : 100 * Double(busy) / Double(all)
    }
}

struct MemoryUsage {
    let bytes: UInt64
    let total: UInt64

    init(anonymous: UInt32, purgeable: UInt32, wired: UInt32, compressed: UInt32,
         pageSize: UInt64, total: UInt64) {
        // Exclude file cache and reclaimable app pages. Count the physical
        // footprint of the compressor, not the original uncompressed data.
        let apps = UInt64(anonymous - min(anonymous, purgeable))
        bytes = min(total, (apps + UInt64(wired) + UInt64(compressed)) * pageSize)
        self.total = total
    }

    var percent: Double { total > 0 ? Double(bytes) / Double(total) * 100 : 0 }
}

struct Reading {
    let time: TimeInterval
    let cpu: Double?
    let gpu: Double?
    let memory: MemoryUsage?
    var temperature = Temperatures()
    var ram: Double? { memory?.percent }
}

struct History {
    static let duration: TimeInterval = 120
    private(set) var samples: [Reading] = []

    mutating func record(_ new: Reading) {
        while let first = samples.first, new.time - first.time > Self.duration || samples.count >= 128 {
            samples.removeFirst()
        }
        samples.append(new)
    }
}

final class Metrics {
    private let temperatures = TemperatureReader()
    private let host = mach_host_self()
    private let total = ProcessInfo.processInfo.physicalMemory
    private let pageSize = UInt64(getpagesize())
    private var previous: CPUTicks?
    private var device: io_service_t = 0
    private var nextSearch: TimeInterval = 0
    private static let statsName = "PerformanceStatistics" as CFString

    deinit {
        disconnectGPU()
        mach_port_deallocate(mach_task_self_, host)
    }

    private func disconnectGPU() {
        if device != 0 { IOObjectRelease(device) }
        device = 0
    }

    func reset() {
        temperatures.reset()
        previous = nil
        disconnectGPU()
        nextSearch = 0
    }

    func read(includeTemperature: Bool = true) -> Reading {
        let now = ProcessInfo.processInfo.systemUptime
        let current = ticks()
        let cpu = previous.flatMap { current?.usage(since: $0) }
        previous = current
        let temperature = includeTemperature ? temperatures.read(at: now) : Temperatures()
        return Reading(time: now, cpu: cpu, gpu: graphics(at: now), memory: memory(), temperature: temperature)
    }

    func resetTemperature() {
        temperatures.reset()
    }

    private func ticks() -> CPUTicks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, count >= 4 else { return nil }
        let t = info.cpu_ticks
        return CPUTicks(user: t.0, system: t.1, idle: t.2, nice: t.3)
    }

    private func memory() -> MemoryUsage? {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return MemoryUsage(anonymous: info.internal_page_count, purgeable: info.purgeable_count,
                           wired: info.wire_count, compressed: info.compressor_page_count,
                           pageSize: pageSize, total: total)
    }

    private func graphics(at now: TimeInterval) -> Double? {
        if device == 0 {
            guard now >= nextSearch else { return nil }
            device = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        }
        // Query a single property on the cached service. A missing key is
        // different from a zero reading and must not show as an idle GPU.
        guard device != 0,
              let property = IORegistryEntryCreateCFProperty(device, Self.statsName, kCFAllocatorDefault, 0),
              let dictionary = property.takeRetainedValue() as? NSDictionary,
              let usage = dictionary["Device Utilization %"] as? NSNumber,
              (0...100).contains(usage.doubleValue) else {
            disconnectGPU()
            nextSearch = now + 30
            return nil
        }
        return usage.doubleValue
    }

    static var chip: String {
        var buffer = [CChar](repeating: 0, count: 128)
        var size = buffer.count
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return "Mac" }
        return String(cString: buffer)
    }
}
