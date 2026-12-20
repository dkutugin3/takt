import AppKit

@main
struct Interface {
    static let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    static let delegate = Takt()

    static func render(_ view: NSView, _ name: String) {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua
        NSColor(white: dark ? 0.125 : 0.96, alpha: 1).setFill()
        NSRect(origin: .zero, size: rep.size).fill(using: .destinationOver)
        NSGraphicsContext.restoreGraphicsState()
        try! rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
    }

    static func renderBar(_ bar: Bar, _ name: String) {
        let picture = bar.image()
        let w = Int(picture.size.width) + 10
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * 2, pixelsHigh: 56,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: 2, y: 2)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: w, height: 28).fill()
        picture.draw(at: NSPoint(x: 5, y: 3), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        try! bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
    }

    static func example(_ i: Int) -> Reading {
        let memory = MemoryUsage(anonymous: UInt32(9790 + (i * 919) % 500), purgeable: 33, wired: 775, compressed: 540,
                                 pageSize: 1 << 20, total: 16 << 30)
        let cpu = 18 + Double((i * 317 + i * i * 19) % 56)
        let gpu = 6 + Double((i * 7 + i * i * 11) % 29) + (i % 7 == 4 ? 26 : 0)
        return Reading(time: Double(i * 5), cpu: cpu, gpu: gpu, memory: memory, temperature: Temperatures(cpu: 64, gpu: 53))
    }

    static func verifyLists(_ dashboard: Dashboard, done: @escaping () -> Void) {
        precondition(dashboard.graphButtons.count == 3 && dashboard.processes == nil)
        func click(_ kind: Resource) {
            let button = dashboard.graphButtons[kind.rawValue]
            let point = NSPoint(x: button.frame.midX, y: button.frame.maxY - 22)
            precondition(dashboard.hitTest(dashboard.convert(point, to: dashboard.superview)) === button, "Graph must receive clicks")
            button.performClick(nil)
            precondition(dashboard.processes?.kind == kind)
        }
        func inspect(_ expected: Resource, next: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.65) {
                guard let list = dashboard.processes, list.kind == expected, let result = list.latest else {
                    fatalError("Missing process measurement")
                }
                let values = result.rows.map(\.value)
                precondition(values == values.sorted(by: >) && values.count <= Ranking.limit)
                precondition(Set(result.rows.map(\.pid)).count == values.count)
                if expected != .gpu { precondition(!values.isEmpty) }
                print(expected.name, "rows", result.rows.count, "covered", result.covered)
                render(dashboard, "process-" + expected.name)
                next()
            }
        }
        func select(_ kind: Resource) {
            let selector = dashboard.processes!.selector
            selector.selectedSegment = kind.rawValue
            precondition(selector.sendAction(selector.action, to: selector.target))
            precondition(dashboard.processes?.kind == kind)
        }
        click(.cpu)
        inspect(.cpu) {
            dashboard.processes!.back.performClick(nil)
            precondition(dashboard.processes == nil)
            dashboard.appearance = NSAppearance(named: .aqua)
            click(.gpu)
            inspect(.gpu) {
                dashboard.processes!.back.performClick(nil)
                precondition(dashboard.processes == nil)
                click(.ram)
                inspect(.ram) {
                    select(.gpu)
                    select(.cpu)
                    select(.ram)
                    dashboard.processes!.back.performClick(nil)
                    precondition(dashboard.processes == nil)
                    click(.cpu)
                    select(.gpu)
                    done()
                }
            }
        }
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.applicationIconImage = NSImage(contentsOf: directory.appendingPathComponent("Takt.iconset/icon_128x128.png"))
        app.delegate = delegate
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            guard let button = delegate.item.button else { fatalError("Missing status button") }
            print("Status:", button.frame, button.window?.frame as Any, button.toolTip ?? "nil", button.image?.size as Any)
            render(button, "button")
            let full = MemoryUsage(anonymous: 999, purgeable: 0, wired: 0, compressed: 1, pageSize: 1, total: 1000)
            let worst = Reading(time: 0, cpu: 100, gpu: 100, memory: full, temperature: Temperatures(cpu: 110, gpu: 100))
            renderBar(Bar(worst, singleLine: false), "max")
            renderBar(Bar(worst, singleLine: true), "max-wide")
            var demo = Reading(time: 0, cpu: 8, gpu: 37, memory: example(3).memory)
            let plain = Bar(demo, singleLine: false)
            precondition(plain.image().size.width == 111 && !plain.description.contains("°"))
            demo.temperature = Temperatures(cpu: 64.1, gpu: nil)
            let partial = Bar(demo, singleLine: false)
            precondition(partial.degrees == [64, nil, nil])
            demo.temperature.cpu = 64.35
            precondition(Bar(demo, singleLine: false) == partial)
            demo.temperature.gpu = 53
            let bar = Bar(demo, singleLine: false)
            precondition(bar.description.contains("CPU 8% · 64 °C, GPU 37% · 53 °C, RAM"))
            renderBar(bar, "bar")
            renderBar(Bar(demo, singleLine: true), "bar-wide")
            precondition(button.toolTip?.contains("CPU") == true)
            button.performClick(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let popover = delegate.panel, popover.isShown,
                      let dashboard = popover.contentViewController?.view as? Dashboard else { fatalError("Popover failed") }
                print("Popover:", dashboard.frame, dashboard.window?.frame as Any)
                render(dashboard, "live")
                var history = History()
                for n in 0...24 { history.record(example(n)) }
                dashboard.display(history)
                for (mode, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                    dashboard.appearance = NSAppearance(named: mode)
                    dashboard.display()
                    render(dashboard, name)
                }
                let index = dashboard.interval.selectedSegment
                for i in [0,1,3,index] {
                    dashboard.interval.selectedSegment = i
                    precondition(dashboard.interval.sendAction(dashboard.interval.action, to: dashboard.interval.target))
                    precondition(Settings.interval == Settings.rates[i])
                }
                let menu = delegate.menu()
                print("Options:", menu.items.map { $0.title })
                let wasWide = Settings.singleLine
                menu.performActionForItem(at: 0)
                precondition(Settings.singleLine != wasWide)
                print("Second style:", button.frame, button.image?.size as Any)
                menu.performActionForItem(at: 0)
                precondition(Settings.singleLine == wasWide)
                let wasVisible = Settings.showTemperature
                menu.performActionForItem(at: 1)
                precondition(Settings.showTemperature != wasVisible)
                if !Settings.showTemperature {
                    precondition(button.toolTip?.contains("°") == false && button.image?.size.width == (wasWide ? 204 : 111))
                }
                menu.performActionForItem(at: 1)
                precondition(Settings.showTemperature == wasVisible)
                verifyLists(dashboard) {
                    popover.close()
                    precondition(delegate.panel == nil)
                    precondition(dashboard.processes?.watchIsStopped == true)
                    finish(button, app)
                }
            }
        }
        app.run()
    }

    static func finish(_ button: NSStatusBarButton, _ app: NSApplication) {
        delegate.powerChanged(Notification(name: NSWorkspace.screensDidSleepNotification))
        delegate.powerChanged(Notification(name: NSWorkspace.willSleepNotification))
        delegate.powerChanged(Notification(name: NSWorkspace.didWakeNotification))
        delegate.powerChanged(Notification(name: NSWorkspace.screensDidWakeNotification))
        print("Resume baseline:", button.toolTip ?? "")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            print("Resumed:", button.toolTip ?? "")
            precondition(button.toolTip?.contains("CPU —") == false)
            print("Interface checks passed.")
            app.terminate(nil)
        }
    }
}
