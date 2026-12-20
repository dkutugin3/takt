import AppKit
import ServiceManagement

final class Takt: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let metrics = Metrics()
    private var history = History()
    private var timer: Timer?
    private var pausedFor: Set<String> = []
    private var lastBar: Bar?
    private(set) var item: NSStatusItem!
    private(set) var panel: NSPopover?
    private var dashboard: Dashboard? { panel?.contentViewController?.view as? Dashboard }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Takt"
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            button.setAccessibilityLabel("Takt")
        }
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                      NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                      NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(powerChanged(_:)), name: event, object: nil)
        }
        start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let item { NSStatusBar.system.removeStatusItem(item) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let button = item?.button, panel?.isShown != true { show(button) }
        return true
    }

    @objc func powerChanged(_ note: Notification) {
        let wasRunning = pausedFor.isEmpty
        switch note.name {
        case NSWorkspace.willSleepNotification: pausedFor.insert("mac")
        case NSWorkspace.didWakeNotification: pausedFor.remove("mac")
        case NSWorkspace.screensDidSleepNotification: pausedFor.insert("display")
        case NSWorkspace.screensDidWakeNotification: pausedFor.remove("display")
        case NSWorkspace.sessionDidResignActiveNotification: pausedFor.insert("session")
        case NSWorkspace.sessionDidBecomeActiveNotification: pausedFor.remove("session")
        default: break
        }
        if wasRunning && !pausedFor.isEmpty {
            timer?.invalidate()
            timer = nil
            metrics.reset()
            history = History()
            panel?.close()
        } else if !wasRunning && pausedFor.isEmpty {
            start()
        }
    }

    private func start() {
        sample()
        schedule(initial: true)
    }

    private func schedule(initial: Bool = false) {
        timer?.invalidate()
        guard pausedFor.isEmpty else { return }
        let period = TimeInterval(Settings.interval)
        // The first short interval establishes a CPU delta on launch and wake.
        let alarm = Timer(fire: Date(timeIntervalSinceNow: initial ? 0.8 : period), interval: period,
                          repeats: true) { [weak self] _ in self?.sample() }
        alarm.tolerance = min(0.5, period * 0.1)
        RunLoop.main.add(alarm, forMode: .common)
        timer = alarm
    }

    private func sample() {
        let reading = metrics.read(includeTemperature: Settings.showTemperature)
        history.record(reading)
        refreshBar(reading)
        if panel?.isShown == true { dashboard?.display(history) }
    }

    private func refreshBar(_ reading: Reading) {
        let bar = Bar(reading, singleLine: Settings.singleLine)
        guard bar != lastBar, let button = item.button else { return }
        lastBar = bar
        button.image = bar.image()
        button.toolTip = bar.description
        button.setAccessibilityValue(bar.description)
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            panel?.close()
            showMenu(button)
        } else if let panel, panel.isShown {
            panel.performClose(nil)
        } else {
            show(button)
        }
    }

    private func show(_ button: NSStatusBarButton) {
        let content = Dashboard()
        content.interval.target = self
        content.interval.action = #selector(rateChanged(_:))
        content.options.target = self
        content.options.action = #selector(showMenu(_:))
        content.display(history)
        let controller = NSViewController()
        controller.view = content
        let popover = NSPopover()
        popover.delegate = self
        popover.contentViewController = controller
        popover.contentSize = Dashboard.size
        popover.behavior = .transient
        popover.animates = false
        panel = popover
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverWillClose(_ notification: Notification) {
        if let closing = notification.object as? NSPopover, closing === panel {
            dashboard?.processes?.stop()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover, closed === panel {
            panel = nil
        }
    }

    @objc private func rateChanged(_ sender: NSSegmentedControl) {
        guard Settings.rates.indices.contains(sender.selectedSegment) else { return }
        Settings.interval = Settings.rates[sender.selectedSegment]
        schedule()
    }

    func menu() -> NSMenu {
        let result = NSMenu()
        func add(_ name: String, _ action: Selector, checked: Bool = false, shortcut: String = "") {
            let item = NSMenuItem(title: name, action: action, keyEquivalent: shortcut)
            item.target = self
            item.state = checked ? .on : .off
            result.addItem(item)
        }
        add("Показывать в одну строку", #selector(changeLayout), checked: Settings.singleLine)
        add("Показывать температуру", #selector(changeTemperature), checked: Settings.showTemperature)
        let status = SMAppService.mainApp.status
        let loginTitle = status == .requiresApproval ? "Разрешить автозапуск в настройках…" : "Запускать при входе"
        add(loginTitle, #selector(changeLogin), checked: status == .enabled)
        result.addItem(.separator())
        add("Открыть «Мониторинг системы»", #selector(activityMonitor))
        result.addItem(.separator())
        add("Завершить Takt", #selector(quit), shortcut: "q")
        return result
    }

    @objc private func showMenu(_ sender: NSButton) {
        let anchor = NSPoint(x: sender.bounds.minX, y: sender.isFlipped ? sender.bounds.maxY : sender.bounds.minY)
        menu().popUp(positioning: nil, at: anchor, in: sender)
    }

    @objc private func changeLayout() {
        Settings.singleLine.toggle()
        if let reading = history.samples.last { refreshBar(reading) }
    }

    @objc private func changeTemperature() {
        Settings.showTemperature.toggle()
        metrics.resetTemperature()
        if pausedFor.isEmpty { sample() }
    }

    @objc private func changeLogin() {
        let login = SMAppService.mainApp
        do {
            if login.status == .enabled {
                try login.unregister()
            } else {
                if login.status != .requiresApproval { try login.register() }
                if login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Не удалось изменить автозапуск Takt"
            alert.runModal()
        }
    }

    @objc private func activityMonitor() {
        panel?.close()
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
