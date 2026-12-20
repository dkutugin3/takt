import AppKit

extension Resource {
    func temperatureLabel(_ reading: Reading) -> String? {
        switch self {
        case .cpu: return Temperatures.label(reading.temperature.cpu)
        case .gpu: return Temperatures.label(reading.temperature.gpu)
        case .ram: return nil
        }
    }

    var tint: NSColor {
        let light, dark: NSColor
        switch self {
        case .cpu:
            light = .init(srgbRed: 0.07, green: 0.43, blue: 0.89, alpha: 1)
            dark = .init(srgbRed: 0.34, green: 0.71, blue: 1, alpha: 1)
        case .gpu:
            light = .init(srgbRed: 0, green: 0.55, blue: 0.46, alpha: 1)
            dark = .init(srgbRed: 0.18, green: 0.85, blue: 0.71, alpha: 1)
        case .ram:
            light = .init(srgbRed: 0.87, green: 0.44, blue: 0.09, alpha: 1)
            dark = .init(srgbRed: 1, green: 0.69, blue: 0.32, alpha: 1)
        }
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}

// One accessible target for the entire metric row, including its graph.
final class GraphButton: NSButton {
    private let tint: NSColor
    private var hovered = false { didSet { needsDisplay = true } }

    init(_ kind: Resource, y: CGFloat) {
        tint = kind.tint
        super.init(frame: NSRect(x: 8, y: y - 4, width: 320, height: 89))
        tag = kind.rawValue
        isBordered = false
        title = ""
        toolTip = "Показать процессы · \(kind.name)"
        setAccessibilityLabel("Процессы по \(kind.name)")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func viewDidHide() { super.viewDidHide(); hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        if hovered || isHighlighted {
            tint.withAlphaComponent(isHighlighted ? 0.14 : 0.065).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11).fill()
        }
        let y: CGFloat = isFlipped ? 18 : bounds.height - 18
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 303, y: y - 4))
        arrow.line(to: NSPoint(x: 307, y: y))
        arrow.line(to: NSPoint(x: 303, y: y + 4))
        arrow.lineWidth = 1.65
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        (hovered ? tint : .tertiaryLabelColor).setStroke()
        arrow.stroke()
    }
}

private final class Score: NSView {
    var portion: CGFloat = 0 { didSet { needsDisplay = true } }
    var tint: NSColor = .controlAccentColor
    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        tint.withAlphaComponent(0.055).setFill()
        box.fill()
        box.addClip()
        tint.withAlphaComponent(0.13).setFill()
        NSRect(x: 0, y: 0, width: bounds.width * portion, height: bounds.height).fill()
    }
}

private final class ProcessRow: NSView {
    private let name = NSTextField(labelWithString: "")
    private let pid = NSTextField(labelWithString: "")
    private let value = NSTextField(labelWithString: "")
    private let score = Score(frame: NSRect(x: 220, y: 3, width: 80, height: 23))

    init(index: Int) {
        super.init(frame: NSRect(x: 18, y: CGFloat(133 + index * 30), width: 300, height: 29))
        addSubview(score)
        name.frame = NSRect(x: 0, y: 5, width: 161, height: 19)
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.lineBreakMode = .byTruncatingMiddle
        name.maximumNumberOfLines = 1
        pid.frame = NSRect(x: 160, y: 6, width: 52, height: 17)
        pid.alignment = .right
        pid.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        pid.textColor = .secondaryLabelColor
        value.frame = NSRect(x: 221, y: 5, width: 74, height: 19)
        value.alignment = .right
        value.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        for text in [name, pid, value] { addSubview(text) }
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func display(_ entry: RankedProcess, kind: Resource, largest: Double, tint: NSColor) {
        if name.stringValue != entry.name {
            name.stringValue = entry.name
            name.toolTip = entry.name
        }
        pid.stringValue = String(entry.pid)
        value.stringValue = entry.formatted(for: kind)
        score.tint = tint
        score.portion = largest > 0 ? min(1, entry.value / largest) : 0
        isHidden = false
    }
}

final class ProcessPanel: NSView {
    override var isFlipped: Bool { true }
    let back = NSButton(title: "Графики", target: nil, action: nil)
    let selector = NSSegmentedControl(labels: Resource.allCases.map(\.name), trackingMode: .selectOne, target: nil, action: nil)
    private let current = NSTextField(labelWithString: "")
    private let heading = NSTextField(labelWithString: "")
    private let subheading = NSTextField(labelWithString: "")
    private let status = NSTextField(wrappingLabelWithString: "")
    private let note = NSTextField(labelWithString: "")
    private let rows = (0..<Ranking.limit).map(ProcessRow.init)
    private var plot: Trace?
    private var history = History()
    private var watch: ProcessWatch?
    var watchIsStopped: Bool { watch == nil }
    private(set) var kind: Resource
    private(set) var latest: Ranking?
    var onBack: (() -> Void)?

    init(_ resource: Resource, history: History) {
        self.kind = resource
        self.history = history
        super.init(frame: NSRect(origin: .zero, size: Dashboard.size))
        back.isBordered = false
        back.image = NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
        back.imagePosition = .imageLeading
        back.font = .systemFont(ofSize: 13, weight: .medium)
        back.frame = NSRect(x: 10, y: 13, width: 88, height: 28)
        back.target = self
        back.action = #selector(closeList)
        back.setAccessibilityLabel("Вернуться к графикам")
        addSubview(back)
        selector.segmentStyle = .rounded
        selector.frame = NSRect(x: 119, y: 12, width: 199, height: 30)
        selector.setAccessibilityLabel("Сортировка процессов")
        selector.target = self
        selector.action = #selector(switchMetric)
        addSubview(selector)
        current.frame = NSRect(x: 17, y: 49, width: 95, height: 32)
        current.font = .monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
        current.toolTip = "Общая загрузка Mac"
        addSubview(current)
        func caption(_ view: NSTextField, _ rect: NSRect, _ align: NSTextAlignment = .left) {
            view.frame = rect
            view.alignment = align
            view.font = .systemFont(ofSize: 11.5, weight: .medium)
            view.textColor = .secondaryLabelColor
            addSubview(view)
        }
        caption(subheading, NSRect(x: 18, y: 79, width: 92, height: 16))
        caption(NSTextField(labelWithString: "Процесс"), NSRect(x: 18, y: 113, width: 150, height: 17))
        caption(NSTextField(labelWithString: "PID"), NSRect(x: 178, y: 113, width: 52, height: 17), .right)
        caption(heading, NSRect(x: 232, y: 113, width: 82, height: 17), .right)
        for y in [103, 378] {
            let rule = NSBox(frame: NSRect(x: 18, y: y, width: 300, height: 1))
            rule.boxType = .separator
            addSubview(rule)
        }
        for row in rows { addSubview(row) }
        caption(note, NSRect(x: 10, y: 391, width: 316, height: 18), .center)
        status.frame = NSRect(x: 26, y: 228, width: 284, height: 65)
        status.alignment = .center
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: 13)
        addSubview(status)
        select(resource)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func closeList() { onBack?() }
    @objc private func switchMetric() {
        if let next = Resource(rawValue: selector.selectedSegment), next != kind { select(next) }
    }

    func stop() {
        watch?.stop()
        watch = nil
    }

    private func select(_ resource: Resource) {
        stop()
        kind = resource
        latest = nil
        selector.selectedSegment = kind.rawValue
        heading.stringValue = "↓ " + (kind == .ram ? "Память" : kind.name)
        for row in rows { row.isHidden = true }
        status.stringValue = kind == .ram ? "Получаем данные…" : "Измеряем нагрузку \(kind.name)…"
        status.isHidden = false
        note.stringValue = ""
        plot?.removeFromSuperview()
        let graph = Trace(frame: NSRect(x: 106, y: 48, width: 214, height: 47), metric: kind.path, tint: kind.tint)
        graph.toolTip = "Общая загрузка \(kind.name) за 2 минуты"
        plot = graph
        addSubview(graph)
        updateGraph()
        watch = ProcessWatch(kind, interval: Settings.interval) { [weak self] result in self?.show(result) }
    }

    func display(_ newHistory: History) {
        history = newHistory
        updateGraph()
    }

    private func updateGraph() {
        plot?.samples = history.samples
        let last = history.samples.last
        current.stringValue = Bar.percent(last?[keyPath: kind.path])
        let temperature = last.flatMap(kind.temperatureLabel)
        subheading.stringValue = temperature ?? (kind == .ram ? "Занято" : "Загрузка")
        subheading.toolTip = temperature == nil ? nil : "Средняя температура \(kind.name)"
    }

    private func show(_ ranking: Ranking) {
        latest = ranking
        let largest = ranking.rows.first?.value ?? 0
        let tint = kind.tint
        for (i, row) in rows.enumerated() {
            if i < ranking.rows.count {
                row.display(ranking.rows[i], kind: kind, largest: largest, tint: tint)
            } else { row.isHidden = true }
        }
        status.isHidden = !ranking.rows.isEmpty
        if ranking.rows.isEmpty {
            if ranking.covered == 0 {
                status.stringValue = kind == .gpu ? "Драйвер не передал данные GPU по процессам." : "Нет доступных данных по процессам."
            } else {
                status.stringValue = "За этот интервал активности \(kind.name) не обнаружено."
            }
        }
        let coverage = "Доступно \(ranking.covered) из \(ranking.total)"
        switch kind {
        case .cpu:
            note.stringValue = "100% = одно ядро  ·  \(coverage)"
            note.toolTip = "Вверху показана загрузка всего CPU. В таблице процесс на нескольких ядрах может превысить 100%."
        case .gpu:
            note.stringValue = "Время GPU  ·  Очереди могут перекрываться"
            note.toolTip = "Суммарное время работы очередей процесса в процентах от длительности замера. Драйвер может показывать не все процессы."
        case .ram:
            note.stringValue = "\(coverage) процессов"
            note.toolTip = "Объём физической памяти, который macOS относит к процессу. Некоторые системные процессы недоступны."
        }
    }
}
