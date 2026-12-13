import Foundation

@main
struct Check {
    static func main() {
        let before = CPUTicks(user: UInt32.max - 1, system: 0, idle: 5, nice: 0)
        let after = CPUTicks(user: 1, system: 1, idle: 10, nice: 1)
        precondition(after.usage(since: before) == 50)
        precondition(after.usage(since: after) == nil)
        precondition(CPUTicks(user: 1, system: 1, idle: 11, nice: 1).usage(since: after) == 0)
        precondition(CPUTicks(user: 1, system: 2, idle: 10, nice: 1).usage(since: after) == 100)
        let m = MemoryUsage(anonymous: 8, purgeable: 4, wired: 1, compressed: 3, pageSize: 1024, total: 16384)
        precondition(m.bytes == 8192 && m.percent == 50)
        let edge = MemoryUsage(anonymous: 1, purgeable: 2, wired: 1, compressed: 2, pageSize: 1, total: 2)
        precondition(edge.bytes == 2 && edge.percent == 100)
        var history = History()
        for i in 0...2000 {
            history.record(Reading(time: Double(i), cpu: 1, gpu: 2, memory: m))
        }
        precondition(history.samples.count == 121 && history.samples.first?.time == 1880)
        print("Counter, RAM and history checks passed.")
        let monitor = Metrics()
        print(Metrics.chip, ProcessInfo.processInfo.physicalMemory)
        precondition(monitor.read().cpu == nil)
        for _ in 1...4 {
            Thread.sleep(forTimeInterval: 1)
            let r = monitor.read()
            let fields = [r.cpu, r.gpu, r.ram].map { $0.map { String(format: "%.2f%%", $0) } ?? "unavailable" }
            print("CPU GPU RAM", fields.joined(separator: " "), r.memory?.bytes ?? 0)
        }
        monitor.reset()
        precondition(monitor.read().cpu == nil)
    }
}
