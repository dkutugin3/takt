import Foundation
import IOKit

struct Temperatures: Equatable {
    var cpu: Double?
    var gpu: Double?

    static func degrees(_ value: Double?) -> Int? {
        guard let value, valid(value) else { return nil }
        return Int(value.rounded())
    }

    static func label(_ value: Double?) -> String? {
        degrees(value).map { "\($0) °C" }
    }

    private static func valid(_ value: Double) -> Bool {
        value.isFinite && (10...125).contains(value)
    }

    static func average(_ values: some Sequence<Double>) -> Double? {
        var sum = 0.0, count = 0
        for value in values where valid(value) {
            sum += value
            count += 1
        }
        return count == 0 ? nil : sum / Double(count)
    }
}

final class TemperatureReader {
    private var connection: io_connect_t = 0
    private var cpuKeys: [UInt32] = []
    private var gpuKeys: [UInt32] = []
    private var retryAt: TimeInterval = 0
    private var failures = 0
    private lazy var candidates = Self.sensorNames(for: Metrics.chip)

    // Model-specific names prevent mixing thermal limits and calibration
    // values with core readings. Only available Float32 channels are read.
    // Reference: https://github.com/sebhildebrandt/macos-smc/blob/main/docs/smc-keys.md
    static func sensorNames(for chip: String) -> (cpu: [String], gpu: [String]) {
        let model = chip.split(separator: " ").dropFirst().first
        switch model {
        case "M1":
            return (["Tp01","Tp05","Tp09","Tp0D","Tp0H","Tp0L","Tp0P","Tp0T","Tp0X","Tp0b"],
                    ["Tg05","Tg0D","Tg0L","Tg0T"])
        case "M2":
            return (["Tp01","Tp05","Tp09","Tp0D","Tp0X","Tp0b","Tp0f","Tp0j","Tp1h","Tp1l","Tp1p","Tp1t"],
                    ["Tg0f","Tg0j"])
        case "M3":
            return (["Tp05","Tp0D","Tp0L","Tp0b","Tp0h","Tp0n","Tp0z","Tp1F","Tp1R",
                     "Te05","Te0H","Te0L","Te0Q","Te0S"],
                    ["Tg04","Tg05","Tg0C","Tg0D","Tg0K","Tg0L"])
        case "M4":
            let variant = chip == "Apple M4" ? ["Tg0G","Tg0H"] : ["Tg1U","Tg1k"]
            return (["Tp01","Tp05","Tp09","Tp0D","Tp0V","Tp0Y","Tp0b","Tp0e","Te05","Te09","Te0H","Te0S"],
                    variant + ["Tg0K","Tg0L","Tg0d","Tg0e","Tg0j","Tg0k"])
        case "M5":
            let suffixes = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
            return (["Tp00","Tp04","Tp08","Tp0C","Tp0G","Tp0K","Tp0O","Tp0R","Tp0U",
                     "Tp0X","Tp0a","Tp0d","Tp0g","Tp0j","Tp0m","Tp0p","Tp0u","Tp0y"],
                    ["Tg0","Tg1"].flatMap { prefix in suffixes.map { prefix + String($0) } })
        default:
            return ([], [])
        }
    }

    deinit { reset() }

    func reset() {
        if connection != 0 { IOServiceClose(connection) }
        connection = 0
        cpuKeys.removeAll()
        gpuKeys.removeAll()
        failures = 0
        retryAt = 0
    }

    private func available(_ names: [String]) -> [UInt32] {
        names.compactMap { name in
            let key = name.utf8.reduce(UInt32.zero) { ($0 << 8) | UInt32($1) }
            return takt_temperature_available(connection, key) ? key : nil
        }
    }

    private func open() -> Bool {
        guard !candidates.cpu.isEmpty || !candidates.gpu.isEmpty else { return false }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var port: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS, port != 0 else { return false }
        connection = port
        cpuKeys = available(candidates.cpu)
        gpuKeys = available(candidates.gpu)
        return !cpuKeys.isEmpty || !gpuKeys.isEmpty
    }

    func read(at time: TimeInterval) -> Temperatures {
        if time < retryAt { return Temperatures() }
        if connection == 0 && !open() {
            reset()
            retryAt = time + 60
            return Temperatures()
        }
        let port = connection
        func mean(_ keys: [UInt32]) -> Double? {
            Temperatures.average(keys.lazy.map { Double(takt_temperature_read(port, $0)) })
        }
        let measured = Temperatures(cpu: mean(cpuKeys), gpu: mean(gpuKeys))
        failures = measured == Temperatures() ? failures + 1 : 0
        if failures >= 3 {
            reset()
            retryAt = time + 30
        }
        return measured
    }
}
