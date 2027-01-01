import AppKit
import CoreBluetooth

final class Panel: NSObject, NSApplicationDelegate {
    private let radio = Radio()
    private let events = EventLog()
    private var devices: [CBPeripheral] = []
    private var window: NSWindow!
    private let picker = NSPopUpButton()
    private let rounds = NSPopUpButton()
    private let mode = NSPopUpButton()
    private let scan = NSButton(title: "Scan", target: nil, action: #selector(search))
    private let start = NSButton(title: "Start test", target: nil, action: #selector(run))
    private let stop = NSButton(title: "Stop", target: nil, action: #selector(cancel))
    private let status = NSTextField(wrappingLabelWithString: "Disconnect other badge apps, then scan for a badge.")
    private let hint = NSTextField(wrappingLabelWithString: "")
    private var running = false
    private var tests: [Trial] {
        switch mode.indexOfSelectedItem {
        case 1: return [.idle]
        case 2: return [.reads]
        case 3: return [.idle, .reads, .upload(0), .upload(30), .upload(100)]
        case 4: return [.upload(0), .upload(30), .upload(100)]
        case 5: return [.history]
        default: return [.idle, .reads]
        }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1210, height: 550),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Badge Link Test"
        window.contentMinSize = NSSize(width: 1030, height: 530)
        window.isReleasedWhenClosed = false
        let view = window.contentView!
        func add(_ v: NSView, _ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat,
                 _ mask: NSView.AutoresizingMask = [.minYMargin]) {
            v.frame = NSRect(x: x, y: 550 - top - height, width: width, height: height)
            v.autoresizingMask = mask
            view.addSubview(v)
        }
        func label(_ text: String, _ x: CGFloat, _ top: CGFloat, size: CGFloat = 13) {
            let field = NSTextField(labelWithString: text)
            field.font = .systemFont(ofSize: size, weight: .semibold)
            add(field, x, top, 258, size + 8)
        }
        label("Bluetooth tests", 23, 21, size: 21)
        label("Event log", 344, 21, size: 21)
        let divider = NSBox()
        divider.boxType = .separator
        add(divider, 318, 0, 1, 550, [.height])
        for b in [scan, start, stop] { b.target = self }
        add(scan, 217, 19, 84, 31)
        label("Badge", 23, 76)
        picker.addItem(withTitle: "Scan to find nearby badges")
        add(picker, 18, 98, 284, 32)
        mode.addItems(withTitles: ["Read only", "Idle connection", "Repeated access reads",
                                   "Reads and uploads", "Uploads at three speeds", "Fetch badge history"])
        mode.target = self
        mode.action = #selector(updateControls)
        rounds.addItems(withTitles: ["1 round", "3 rounds", "5 rounds", "10 rounds"])
        rounds.selectItem(at: 1)
        label("Test", 23, 146)
        add(mode, 18, 167, 284, 32)
        add(rounds, 18, 207, 284, 32)
        hint.textColor = .secondaryLabelColor
        add(hint, 23, 250, 272, 94)
        add(start, 18, 345, 180, 34)
        start.bezelColor = .controlAccentColor
        add(stop, 201, 345, 101, 34)
        label("Status", 23, 400)
        status.isSelectable = true
        status.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        add(status, 23, 426, 271, 88)
        add(events.reveal, 968, 18, 110, 31, [.minXMargin, .minYMargin])
        add(events.save, 1082, 18, 110, 31, [.minXMargin, .minYMargin])
        add(events.category, 339, 65, 160, 32)
        add(events.search, 508, 68, 545, 24, [.width, .minYMargin])
        add(events.follow, 1060, 64, 132, 32, [.minXMargin, .minYMargin])
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        add(scroll, 344, 107, 843, 389, [.width, .height])
        events.output.frame = NSRect(origin: .zero, size: scroll.contentSize)
        scroll.documentView = events.output
        add(events.counter, 344, 509, 240, 22, [.maxYMargin])
        let legend = NSTextField(labelWithString: "UTC   ·   Elapsed seconds   ·   Event")
        legend.alignment = .right
        legend.textColor = .secondaryLabelColor
        legend.font = .systemFont(ofSize: 12)
        add(legend, 870, 509, 317, 22, [.minXMargin, .maxYMargin])
        radio.status = { [weak self] text in self?.status.stringValue = text }
        radio.found = { [weak self] p, label in
            guard let self, !self.running, !self.devices.contains(where: { $0.identifier == p.identifier }) else { return }
            if self.devices.isEmpty { self.picker.removeAllItems() }
            self.devices.append(p)
            self.picker.addItem(withTitle: label)
            self.updateControls()
        }
        radio.log = { [weak self] message in
            self?.events.record(message)
            if ["Finished", "Stopped", "FAIL"].contains(where: { message.hasPrefix($0) }) {
                self?.status.stringValue = message
            }
        }
        events.errorHandler = { [weak self] message in
            DispatchQueue.main.async {
                if self?.running == true { self?.radio.stop() }
                self?.status.stringValue = message
            }
        }
        radio.ended = { [weak self] in
            guard let self else { return }
            self.running = false
            self.events.close()
            self.updateControls()
        }
        updateControls()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func updateControls() {
        for control in [scan, picker, mode] as [NSControl] { control.isEnabled = !running }
        rounds.isEnabled = !running && tests != [.history]
        start.isEnabled = !devices.isEmpty && !running
        stop.isEnabled = running
        switch mode.indexOfSelectedItem {
        case 1: hint.stringValue = "Hold the connection for 15 seconds without sending test traffic, then verify access."
        case 2: hint.stringValue = "Read F058 110 times on each connection. No animation writes."
        case 3, 4: hint.stringValue = "Send 110 packets at each speed, waiting 0, 30 or 100 ms after each reply. Full firmware replaces its saved animation."
        case 5: hint.stringValue = "Read the previous connection from TRACE or REF firmware. No animation writes."
        default: hint.stringValue = "Each round checks a 15-second idle connection, then reconnects for 110 access reads. No animation writes."
        }
    }

    @objc private func search() {
        devices.removeAll()
        picker.removeAllItems()
        picker.addItem(withTitle: "Waiting for a badge…")
        radio.scan()
        updateControls()
    }

    @objc private func run() {
        let index = picker.indexOfSelectedItem
        guard !running, devices.indices.contains(index) else { return }
        let count = tests == [.history] ? 1 : [1, 3, 5, 10][rounds.indexOfSelectedItem]
        let plan = (0..<count).flatMap { _ in tests }
        let uploads = plan.filter { if case .upload = $0 { return true }; return false }.count
        if uploads > 0 {
            let alert = NSAlert()
            alert.messageText = "Send \(uploads) test animations?"
            alert.informativeText = "\(picker.title) will receive a moving bar. On full firmware each successful upload replaces the saved animation and updates the clock. MINI, TRACE and REF discard it. Save any artwork you need first."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Send test animations")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        do { try events.begin() }
        catch {
            status.stringValue = "Cannot create log · \(error.localizedDescription)"
            return
        }
        running = true
        updateControls()
        radio.start(devices[index], plan: plan)
    }

    @objc private func cancel() { radio.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ note: Notification) {
        if running { radio.stop() }
        events.close()
    }
}

let app = NSApplication.shared
let panel = Panel()
app.setActivationPolicy(.regular)
app.delegate = panel
let root = NSMenu()
let item = NSMenuItem()
root.addItem(item)
let menu = NSMenu()
menu.addItem(withTitle: "Quit Badge Link Test", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
item.submenu = menu
let edit = NSMenuItem()
root.addItem(edit)
let commands = NSMenu(title: "Edit")
commands.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
commands.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
edit.submenu = commands
app.mainMenu = root
app.run()
