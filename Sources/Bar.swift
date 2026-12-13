import AppKit

struct Bar: Equatable {
    let values: [String]
    let singleLine: Bool
    static let names = ["CPU", "GPU", "RAM"]

    init(_ reading: Reading, singleLine: Bool) {
        values = [reading.cpu, reading.gpu, reading.ram].map(Self.percent)
        self.singleLine = singleLine
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int(value.rounded()))%"
    }

    var description: String {
        zip(Self.names, values).map { "\($0) \($1)" }.joined(separator: ", ")
    }

    // Only the three digits / layout can invalidate the template image.
    // AppKit supplies the menu bar foreground, including the selected state.
    func image() -> NSImage {
        let span: CGFloat = singleLine ? 68 : 37
        let box = NSSize(width: span * 3, height: 22)
        let picture = NSImage(size: box, flipped: false) { _ in
            let ink = NSColor.black
            let nameFont = NSFont.systemFont(ofSize: singleLine ? 10 : 8.5, weight: .semibold)
            let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            for i in Self.names.indices {
                let left = CGFloat(i) * span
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
                func half(_ n: CGFloat) -> CGFloat { (n * 2).rounded() / 2 }
                if singleLine {
                    let x = half(left + (span - name.size().width - 3 - number.size().width) / 2)
                    name.draw(at: CGPoint(x: x, y: 5))
                    number.draw(at: CGPoint(x: x + name.size().width + 3, y: 4))
                } else {
                    name.draw(at: CGPoint(x: half(left + (span - name.size().width) / 2), y: 11.5))
                    number.draw(at: CGPoint(x: half(left + (span - number.size().width) / 2), y: -0.5))
                }
            }
            return true
        }
        picture.isTemplate = true
        return picture
    }
}
