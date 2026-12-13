import Foundation
import IOKit
import Darwin

enum Resource: Int, CaseIterable {
    case cpu, gpu, ram
    var name: String { ["CPU", "GPU", "RAM"][rawValue] }
    var path: KeyPath<Reading, Double?> { [\.cpu, \.gpu, \.ram][rawValue] }
}

struct ProcessID: Hashable {
    let pid: Int32
    // Process start time for CPU and RAM, IOKit client ID for GPU.
    let identity: UInt64
}

struct Snapshot {
    var counters = [ProcessID: UInt64]()
    var clientNames = [Int32: String]()
    var total = 0
    var stamp = mach_absolute_time()
}

struct RankedProcess {
    let pid: Int32
    let name: String
    let value: Double

    func formatted(for resource: Resource) -> String {
        if resource == .ram {
            let mb = value / 1_048_576
            if mb >= 1024 { return String(format: "%.2f ГБ", mb / 1024).replacingOccurrences(of: ".", with: ",") }
            if mb < 1 { return "<1 МБ" }
            return "\(Int(mb.rounded())) МБ"
        }
        if value < 0.1 { return "<0,1%" }
        return String(format: "%.1f%%", value).replacingOccurrences(of: ".", with: ",")
    }
}

struct Ranking {
    static let limit = 8
    let rows: [RankedProcess]
    let covered: Int
    let total: Int
}

enum ProcessReader {
    private static let nsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()

    static func take(_ kind: Resource) -> Snapshot {
        let start = mach_absolute_time()
        var snap = kind == .gpu ? gpu() : tasks(kind)
        snap.stamp = start + (mach_absolute_time() - start) / 2
        return snap
    }

    private static func tasks(_ kind: Resource) -> Snapshot {
        var snap = Snapshot()
        let capacity = max(512, Int(proc_listallpids(nil, 0)) + 128)
        var pids = [Int32](repeating: 0, count: capacity)
        let count = pids.withUnsafeMutableBytes { raw in
            Int(proc_listallpids(raw.baseAddress, Int32(raw.count)))
        }
        guard count > 0 else { return snap }
        snap.counters.reserveCapacity(count)
        for pid in pids.prefix(count) where pid > 0 {
            snap.total += 1
            var usage = rusage_info_v2()
            guard takt_read_usage(pid, &usage) == 0 else { continue }
            let key = ProcessID(pid: pid, identity: usage.ri_proc_start_abstime)
            snap.counters[key] = kind == .ram ? usage.ri_phys_footprint : usage.ri_user_time &+ usage.ri_system_time
        }
        return snap
    }

    private static func gpu() -> Snapshot {
        var snap = Snapshot()
        let accelerator = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard accelerator != 0 else { return snap }
        defer { IOObjectRelease(accelerator) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &iterator) == KERN_SUCCESS else { return snap }
        defer { IOObjectRelease(iterator) }
        while true {
            let client = IOIteratorNext(iterator)
            guard client != 0 else { break }
            defer { IOObjectRelease(client) }
            var identity: UInt64 = 0
            var table: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryGetRegistryEntryID(client, &identity) == KERN_SUCCESS,
                  IORegistryEntryCreateCFProperties(client, &table, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let properties = table?.takeRetainedValue() as NSDictionary?,
                  let owner = properties["IOUserClientCreator"] as? String, owner.hasPrefix("pid "),
                  let comma = owner.firstIndex(of: ","), let pid = Int32(owner[..<comma].dropFirst(4)), pid > 0,
                  let queues = properties["AppUsage"] as? [NSDictionary] else { continue }
            snap.total += 1
            let times = queues.compactMap { ($0["accumulatedGPUTime"] as? NSNumber)?.uint64Value }
            guard !times.isEmpty else { continue }
            snap.counters[ProcessID(pid: pid, identity: identity)] = times.reduce(0, &+)
            snap.clientNames[pid] = owner[owner.index(after: comma)...].trimmingCharacters(in: .whitespaces)
        }
        return snap
    }

    private static func name(_ pid: Int32, fallback: String?) -> String {
        var bytes = [CChar](repeating: 0, count: 256)
        let length = bytes.withUnsafeMutableBytes { buf in proc_name(pid, buf.baseAddress, UInt32(buf.count)) }
        if length > 0 { return String(cString: bytes) }
        if let fallback, !fallback.isEmpty { return fallback }
        return "Процесс \(pid)"
    }

    static func rank(_ kind: Resource, now: Snapshot, previous: Snapshot?) -> Ranking? {
        var denominator = 1.0
        if kind != .ram {
            guard let previous, now.stamp > previous.stamp else { return nil }
            denominator = Double(now.stamp - previous.stamp) * (kind == .gpu ? nsPerTick : 1)
        }
        var totals = [Int32: Double]()
        for (key, counter) in now.counters {
            if kind == .ram {
                if counter > 0 { totals[key.pid] = Double(counter) }
            } else if let last = previous?.counters[key], counter > last {
                // Work in parallel GPU queues can overlap. Sum *deltas* by
                // client before merging by PID, so lost clients don't mask work.
                totals[key.pid, default: 0] += 100 * Double(counter - last) / denominator
            }
        }
        // Only resolve names for visible rows. Equal values are ordered by PID.
        let leaders = totals.sorted { a, b in
            a.value == b.value ? a.key < b.key : a.value > b.value
        }.prefix(Ranking.limit).map {
            RankedProcess(pid: $0.key, name: name($0.key, fallback: now.clientNames[$0.key]), value: $0.value)
        }
        return Ranking(rows: leaders, covered: kind == .gpu ? now.clientNames.count : now.counters.count, total: now.total)
    }
}

// One short-lived sampler, exclusively owned by an open detail page.
// No work is queued for the overview or a closed popover.
final class ProcessWatch {
    private static let queue = DispatchQueue(label: "Takt.ranking", qos: .utility)
    private var previous: Snapshot?
    private var timer: DispatchSourceTimer?
    private var deliver: ((Ranking) -> Void)?
    private let kind: Resource

    init(_ kind: Resource, interval: Int, deliver: @escaping (Ranking) -> Void) {
        self.kind = kind
        self.deliver = deliver
        let source = DispatchSource.makeTimerSource(queue: Self.queue)
        timer = source
        source.setEventHandler { [weak self] in self?.update() }
        source.schedule(deadline: .now() + (kind == .ram ? Double(interval) : 0.85),
                        repeating: .seconds(interval), leeway: .milliseconds(90))
        Self.queue.async { [weak self] in self?.update() }
        source.resume()
    }

    private func update() {
        let now = ProcessReader.take(kind)
        let result = ProcessReader.rank(kind, now: now, previous: previous)
        if kind != .ram { previous = now }
        if let result {
            DispatchQueue.main.async { [weak self] in self?.deliver?(result) }
        }
    }

    func stop() {
        deliver = nil
        timer?.cancel()
        timer = nil
    }

    deinit { timer?.cancel() }
}
