import AppKit

struct Bar: Equatable {
    let values: [String]
    let degrees: [Int?]
    let singleLine: Bool
    static let names = ["CPU", "GPU", "RAM"]

    init(_ reading: Reading, singleLine: Bool) {
        values = [reading.cpu, reading.gpu, reading.ram].map(Self.percent)
        degrees = [reading.temperature.cpu, reading.temperature.gpu, nil].map(Temperatures.degrees)
        self.singleLine = singleLine
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int(value.rounded()))%"
    }

    var description: String {
        Self.names.indices.map { i in
            let heat = degrees[i].map { " · \($0) °C" } ?? ""
            return "\(Self.names[i]) \(values[i])\(heat)"
        }.joined(separator: ", ")
    }

    // Ignore fractional sensor changes when comparing menu bar images.
    // AppKit supplies the menu bar foreground, including the selected state.
    func image() -> NSImage {
        let widths: [CGFloat] = degrees.map { value in
            if value == nil { return singleLine ? 68 : 37 }
            return singleLine ? 98 : 55
        }
        let box = NSSize(width: widths.reduce(0, +), height: 22)
        let picture = NSImage(size: box, flipped: false) { _ in
            let ink = NSColor.black
            let nameFont = NSFont.systemFont(ofSize: singleLine ? 10 : 8.5, weight: .semibold)
            let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            let degreeFont = NSFont.monospacedDigitSystemFont(ofSize: singleLine ? 10.5 : 9, weight: .semibold)
            var left: CGFloat = 0
            for i in Self.names.indices {
                let span = widths[i]
                defer { left += span }
                if i > 0 {
                    ink.withAlphaComponent(0.30).setFill()
                    NSRect(x: left, y: 4, width: 0.5, height: 14).fill()
                }
                let name = NSAttributedString(string: Self.names[i], attributes: [
                    .font: nameFont, .foregroundColor: ink.withAlphaComponent(0.83), .kern: singleLine ? 0 : 0.35
                ])
                let number = NSMutableAttributedString(string: values[i], attributes: [
                    .font: valueFont, .foregroundColor: ink
                ])
                if values[i].hasSuffix("%") {
                    number.addAttributes([.font: NSFont.systemFont(ofSize: 9.5, weight: .medium)],
                                         range: NSRange(location: number.length - 1, length: 1))
                }
                let heat = NSAttributedString(string: degrees[i].map { "\($0)°" } ?? "", attributes: [
                    .font: degreeFont, .foregroundColor: ink
                ])
                let extra = degrees[i] == nil ? 0 : heat.size().width + (singleLine ? 5 : 3)
                func half(_ n: CGFloat) -> CGFloat { (n * 2).rounded() / 2 }
                if singleLine {
                    let x = half(left + (span - name.size().width - 3 - number.size().width - extra) / 2)
                    name.draw(at: CGPoint(x: x, y: 5))
                    let nx = half(x + name.size().width + 3)
                    number.draw(at: CGPoint(x: nx, y: 4))
                    heat.draw(at: CGPoint(x: half(nx + number.size().width + 5), y: 4.5))
                } else {
                    let x = half(left + (span - name.size().width - extra) / 2)
                    name.draw(at: CGPoint(x: x, y: 11.5))
                    heat.draw(at: CGPoint(x: half(x + name.size().width + 3), y: 11))
                    number.draw(at: CGPoint(x: half(left + (span - number.size().width) / 2), y: -0.5))
                }
            }
            return true
        }
        picture.isTemplate = true
        return picture
    }
}
