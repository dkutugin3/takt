import Foundation
import Darwin

// Sum the per-core CPU counters using a different kernel entry point.
func cores() -> (busy: UInt64, idle: UInt64) {
    var count: natural_t = 0
    var buffer: processor_info_array_t?
    var size: mach_msg_type_number_t = 0
    let port = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, port) }
    guard host_processor_info(port, PROCESSOR_CPU_LOAD_INFO, &count, &buffer, &size) == KERN_SUCCESS,
          let values = buffer else { fatalError("host_processor_info") }
    defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: values), vm_size_t(size) * 4) }
    var busy: UInt64 = 0
    var idle: UInt64 = 0
    for i in 0..<Int(size) {
        let v = UInt64(UInt32(bitPattern: values[i]))
        if i % Int(CPU_STATE_MAX) == Int(CPU_STATE_IDLE) { idle += v } else { busy += v }
    }
    return (busy, idle)
}

@main
struct Compare {
    static func main() {
        let monitor = Metrics()
        _ = monitor.read()
        var start = cores()
        for _ in 1...4 {
            Thread.sleep(forTimeInterval: 5)
            let result = monitor.read()
            let stop = cores()
            let busy = Double(stop.busy - start.busy)
            let cpu = 100 * busy / (busy + Double(stop.idle - start.idle))
            print(String(format: "Takt %.2f%%, separate core sum %.2f%%, GPU %.1f%%, RAM %.1f%%",
                         result.cpu ?? -1, cpu, result.gpu ?? -1, result.ram ?? -1))
            start = stop
        }
    }
}
