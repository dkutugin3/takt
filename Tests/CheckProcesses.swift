import Foundation
@main
struct CheckProcesses {
    static func main() {
        let a = ProcessID(pid: 111111, identity: 1)
        let b = ProcessID(pid: 111111, identity: 2)
        let c = ProcessID(pid: 222222, identity: 3)
        let d = ProcessID(pid: 333333, identity: 4)
        let earlier = Snapshot(counters: [a: 100, b: 20, c: 500, d: 200], stamp: 10)
        let later = Snapshot(counters: [a: 140, b: 50, c: 20, ProcessID(pid: d.pid, identity: 5): 400], stamp: 110)
        let cpu = ProcessReader.rank(.cpu, now: later, previous: earlier)!
        precondition(cpu.rows.count == 1 && cpu.rows.first?.value == 70)
        let gpu = ProcessReader.rank(.gpu, now: later, previous: earlier)!
        precondition(gpu.rows.count == 1 && gpu.rows.first?.pid == a.pid)
        precondition(ProcessReader.rank(.gpu, now: later, previous: nil) == nil)
        precondition(ProcessReader.rank(.cpu, now: later, previous: later) == nil)
        let mem = ProcessReader.rank(.ram, now: earlier, previous: nil)!
        precondition(mem.rows.first?.value == 500 && mem.rows.first?.pid == c.pid)
        print("Reset, ID reuse, client aggregation, instantaneous RAM and baseline checks passed.")
        var samples = Resource.allCases.map { ProcessReader.take($0) }
        for _ in 1...3 {
            Thread.sleep(forTimeInterval: 1)
            for k in Resource.allCases {
                let t = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
                let snap = ProcessReader.take(k)
                let result = ProcessReader.rank(k, now: snap, previous: samples[k.rawValue])!
                samples[k.rawValue] = snap
                let ms = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)-t) / 1e6
                print(k.name, result.covered, "/", result.total, String(format:"%.2f ms CPU",ms), result.rows.prefix(4).map { "\($0.name) \($0.pid) \($0.formatted(for: k))" })
            }
        }
    }
}
