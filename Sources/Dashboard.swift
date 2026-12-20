import AppKit

enum Settings {
    static let rates = [1, 3, 5, 10]
    static var interval: Int {
        get {
            let value = UserDefaults.standard.integer(forKey: "interval")
            return rates.contains(value) ? value : 5
        }
        set { UserDefaults.standard.set(newValue, forKey: "interval") }
    }
    static var showTemperature: Bool {
        get { !UserDefaults.standard.bool(forKey: "hideTemperature") }
        set { UserDefaults.standard.set(!newValue, forKey: "hideTemperature") }
    }
    static var singleLine: Bool {
        get { UserDefaults.standard.bool(forKey: "singleLine") }
        set { UserDefaults.standard.set(newValue, forKey: "singleLine") }
    }
}

final class Trace: NSView {
    override var isFlipped: Bool { true }
    var samples: [Reading] = [] { didSet { needsDisplay = true } }
    private let metric: KeyPath<Reading, Double?>
    private let tint: NSColor

    init(frame: NSRect, metric: KeyPath<Reading, Double?>, tint: NSColor) {
        self.metric = metric
        self.tint = tint
        super.init(frame: frame)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let area = bounds.insetBy(dx: 4, dy: 5)
        let grid = NSBezierPath()
        for i in 0...4 {
            let x = area.minX + CGFloat(i) * area.width / 4
            grid.move(to: NSPoint(x: x, y: area.minY))
            grid.line(to: NSPoint(x: x, y: area.maxY))
        }
        for y in [area.minY, area.midY, area.maxY] {
            grid.move(to: NSPoint(x: area.minX, y: y))
            grid.line(to: NSPoint(x: area.maxX, y: y))
        }
        grid.lineWidth = 0.5
        NSColor.labelColor.withAlphaComponent(0.13).setStroke()
        grid.stroke()

        guard let last = samples.last else { return }
        var segment: [NSPoint] = []
        func stroke() {
            defer { segment.removeAll(keepingCapacity: true) }
            guard let first = segment.first, let end = segment.last else { return }
            if segment.count == 1 {
                tint.setFill()
                NSBezierPath(ovalIn: NSRect(x: first.x - 1.5, y: first.y - 1.5, width: 3, height: 3)).fill()
                return
            }
            let line = NSBezierPath()
            line.move(to: first)
            for p in segment.dropFirst() { line.line(to: p) }
            let fill = line.copy() as! NSBezierPath
            fill.line(to: NSPoint(x: end.x, y: area.maxY))
            fill.line(to: NSPoint(x: first.x, y: area.maxY))
            fill.close()
            NSGradient(starting: tint.withAlphaComponent(0.28), ending: tint.withAlphaComponent(0.025))?
                .draw(in: fill, angle: 90)
            tint.setStroke()
            line.lineWidth = 1.8
            line.lineJoinStyle = .round
            line.lineCapStyle = .round
            line.stroke()
        }
        for sample in samples {
            guard let value = sample[keyPath: metric] else { stroke(); continue }
            let x = area.maxX - area.width * (last.time - sample.time) / History.duration
            segment.append(NSPoint(x: x, y: area.maxY - area.height * value / 100))
        }
        let current = segment.last
        stroke()
        if let point = current {
            for radius: CGFloat in [4.5, 2.5] {
                tint.withAlphaComponent(radius > 3 ? 0.20 : 1).setFill()
                NSBezierPath(ovalIn: NSRect(x: point.x - radius, y: point.y - radius,
                                           width: radius * 2, height: radius * 2)).fill()
            }
        }
    }
}

final class Dashboard: NSView {
    override var isFlipped: Bool { true }
    static let size = NSSize(width: 336, height: 420)
    let options = NSButton()
    let interval = NSSegmentedControl(labels: Settings.rates.map { "\($0) с" }, trackingMode: .selectOne, target: nil, action: nil)
    private var plots: [Trace] = []
    private var numbers: [NSTextField] = []
    private var details: [NSTextField] = []
    private let paths = Resource.allCases.map(\.path)
    private var recent = History()
    private(set) var processes: ProcessPanel?
    private(set) var graphButtons: [GraphButton] = []

    private func label(_ value: String, _ rect: NSRect, _ size: CGFloat,
                       weight: NSFont.Weight = .regular, secondary: Bool = false,
                       align: NSTextAlignment = .left) -> NSTextField {
        let view = NSTextField(labelWithString: value)
        view.frame = rect
        view.font = .systemFont(ofSize: size, weight: weight)
        view.textColor = secondary ? .secondaryLabelColor : .labelColor
        view.alignment = align
        view.lineBreakMode = .byTruncatingTail
        addSubview(view)
        return view
    }

    private func separator(at y: CGFloat) {
        let line = NSBox(frame: NSRect(x: 18, y: y, width: 300, height: 1))
        line.boxType = .separator
        addSubview(line)
    }

    init() {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        let icon = NSImageView(frame: NSRect(x: 13, y: 9, width: 46, height: 46))
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        addSubview(icon)
        _ = label("Takt", NSRect(x: 64, y: 12, width: 200, height: 22), 17, weight: .bold)
        let capacity = ProcessInfo.processInfo.physicalMemory >> 30
        _ = label("\(Metrics.chip)  ·  \(capacity) ГБ", NSRect(x: 64, y: 34, width: 205, height: 18),
                  12, secondary: true)
        options.frame = NSRect(x: 285, y: 16, width: 34, height: 32)
        options.title = ""
        options.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "Меню Takt")?
            .withSymbolConfiguration(.init(pointSize: 19, weight: .medium))
        options.imagePosition = .imageOnly
        options.contentTintColor = .secondaryLabelColor
        options.isBordered = false
        options.toolTip = "Вид индикатора, автозапуск и выход"
        options.setAccessibilityLabel("Настройки и выход")
        addSubview(options)
        separator(at: 63)

        let symbols = ["cpu", "square.3.layers.3d", "memorychip"]
        for resource in Resource.allCases {
            let i = resource.rawValue
            let color = resource.tint
            let y = CGFloat(74 + i * 92)
            let symbol = NSImageView(frame: NSRect(x: 19, y: y + 3, width: 21, height: 21))
            symbol.image = NSImage(systemSymbolName: symbols[i], accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 16, weight: .semibold))
            symbol.contentTintColor = color
            addSubview(symbol)
            _ = label(Bar.names[i], NSRect(x: 45, y: y + 5, width: 41, height: 19), 14, weight: .semibold)
            details.append(label("", NSRect(x: 90, y: y + 7, width: 124, height: 18), 12, secondary: true))
            let value = label("—", NSRect(x: 214, y: y, width: 87, height: 29), 21, weight: .semibold, align: .right)
            value.font = .monospacedDigitSystemFont(ofSize: 21, weight: .semibold)
            numbers.append(value)
            let plot = Trace(frame: NSRect(x: 16, y: y + 31, width: 304, height: 50), metric: paths[i], tint: color)
            addSubview(plot)
            plots.append(plot)
            let button = GraphButton(resource, y: y)
            button.target = self
            button.action = #selector(showProcesses(_:))
            graphButtons.append(button)
            addSubview(button)
        }
        _ = label("−2 мин", NSRect(x: 18, y: 341, width: 80, height: 16), 10.5, secondary: true)
        _ = label("−1 мин", NSRect(x: 128, y: 341, width: 80, height: 16), 10.5, secondary: true, align: .center)
        _ = label("сейчас", NSRect(x: 238, y: 341, width: 80, height: 16), 10.5, secondary: true, align: .right)
        separator(at: 366)
        _ = label("Обновление", NSRect(x: 18, y: 385, width: 105, height: 20), 13, weight: .medium)
        interval.segmentStyle = .rounded
        interval.frame = NSRect(x: 132, y: 378, width: 186, height: 30)
        interval.selectedSegment = Settings.rates.firstIndex(of: Settings.interval) ?? 2
        interval.setAccessibilityLabel("Интервал обновления")
        addSubview(interval)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func showProcesses(_ sender: GraphButton) {
        guard processes == nil, let kind = Resource(rawValue: sender.tag) else { return }
        subviews.forEach { $0.isHidden = true }
        let list = ProcessPanel(kind, history: recent)
        list.onBack = { [weak self] in self?.showOverview() }
        processes = list
        addSubview(list)
    }

    private func showOverview() {
        processes?.stop()
        processes?.removeFromSuperview()
        processes = nil
        subviews.forEach { $0.isHidden = false }
        display(recent)
    }

    func display(_ history: History) {
        recent = history
        if let processes { processes.display(history); return }
        guard let last = history.samples.last else { return }
        for i in plots.indices {
            let path = paths[i]
            plots[i].samples = history.samples
            numbers[i].stringValue = Bar.percent(last[keyPath: path])
            let detail: String
            if last[keyPath: path] == nil {
                detail = i == 0 && history.samples.count == 1 ? "Замер…" : "Нет данных"
            } else if i == 2, let ram = last.memory {
                let used = String(format: "%.1f", Double(ram.bytes) / 1_073_741_824).replacingOccurrences(of: ".", with: ",")
                detail = "\(used) из \(ram.total >> 30) ГБ"
            } else {
                let peak = history.samples.compactMap { $0[keyPath: path] }.max()
                detail = "Пик \(Bar.percent(peak))"
            }
            let temperature = Resource(rawValue: i)?.temperatureLabel(last)
            details[i].stringValue = [temperature, detail].compactMap { $0 }.joined(separator: " · ")
        }
    }
}
