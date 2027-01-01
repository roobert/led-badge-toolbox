import CoreBluetooth
import Foundation

private func id(_ text: String) -> CBUUID { CBUUID(string: text) }
private func describe(_ error: Error?) -> String {
    guard let error = error as NSError? else { return "Disconnected" }
    return "\(error.domain) \(error.code) · \(error.localizedDescription)"
}

final class Radio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var status: (String) -> Void = { _ in }
    var log: (String) -> Void = { _ in }
    var found: (CBPeripheral, String) -> Void = { _, _ in }
    var ended: () -> Void = {}
    private lazy var central = CBCentralManager(delegate: self, queue: .main)
    private var target: CBPeripheral?
    private var state: Suite?
    private var scanning = false
    private var stopping = false
    private var connecting = false
    private var closing = false
    private var pending = Set<CBUUID>()
    private var chars = [String: CBCharacteristic]()
    private var deadline: Timer?
    private var pace: Timer?
    private var upload = Data()
    private var accessStart: TimeInterval = 0
    private var sent: TimeInterval = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func arm(_ seconds: TimeInterval, _ body: @escaping (Radio) -> Void) {
        deadline?.invalidate()
        deadline = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            if let self { body(self) }
        }
    }

    private func delay(_ seconds: TimeInterval, _ body: @escaping (Radio) -> Void) {
        pace?.invalidate()
        pace = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            if let self { body(self) }
        }
    }

    func scan() {
        guard state == nil else { return }
        if scanning { central.stopScan() }
        scanning = true
        log("Scan started · FEE0")
        status("Scanning for badges…")
        if central.state != .unknown { centralManagerDidUpdateState(central) }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        log("Central state · \(central.state.rawValue)")
        if central.state == .poweredOn {
            if scanning {
                central.scanForPeripherals(withServices: [id("FEE0")])
                arm(10) { radio in
                    radio.central.stopScan()
                    radio.scanning = false
                    radio.log("Scan complete")
                    radio.status("Scan complete. Choose one badge and start the test.")
                }
            }
        } else if central.state != .unknown {
            let message = central.state == .unauthorized ? "Allow Bluetooth access for Badge Link Test." : "Bluetooth unavailable. Turn it on and scan again."
            scanning = false
            deadline?.invalidate()
            if state != nil { log("Stopped · \(message)"); finish() }
            status(message)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi RSSI: NSNumber) {
        guard scanning else { return }
        let name = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? "Badge"
        log("Discovered \(p.identifier.uuidString.prefix(6)) · \(RSSI) dBm")
        found(p, "\(name) · \(p.identifier.uuidString.prefix(6)) · \(RSSI) dBm")
    }

    func start(_ p: CBPeripheral, plan: [Trial]) {
        guard state == nil, central.state == .poweredOn, p.state == .disconnected else {
            status("Disconnect the badge in other apps and scan again.")
            ended()
            return
        }
        central.stopScan()
        scanning = false
        stopping = false
        target = p
        state = Suite(plan: plan)
        log("Device \(p.identifier.uuidString.prefix(6)) · \(plan.count) trials")
        drive()
    }

    func stop() {
        guard state != nil else { return }
        stopping = true
        log("Stopped by user")
        close()
    }

    private func drain() {
        for message in state?.takeMessages() ?? [] { log(message) }
    }

    private func finish() {
        deadline?.invalidate()
        pace?.invalidate()
        target?.delegate = nil
        target = nil
        state = nil
        closing = false
        connecting = false
        chars.removeAll()
        ended()
    }

    private func fail(_ reason: String, fatal: Bool = false) {
        state?.fail(reason, fatal: fatal)
        drain()
        close()
    }

    private func close() {
        guard !closing, let p = target else { return }
        pace?.invalidate()
        deadline?.invalidate()
        closing = true
        if p.state == .disconnected && !connecting { closed(); return }
        arm(10) { radio in
            radio.log("Stopped · disconnect did not complete")
            radio.finish()
        }
        log("Disconnect requested")
        central.cancelPeripheralConnection(p)
    }

    private func closed() {
        deadline?.invalidate()
        pace?.invalidate()
        target?.delegate = nil
        connecting = false
        chars.removeAll()
        pending.removeAll()
        if stopping { finish(); return }
        state?.disconnected()
        drain()
        if state?.action == .done { finish(); return }
        status("Disconnected · waiting two seconds before the next connection")
        delay(2) { radio in
            if radio.stopping { radio.finish() }
            else { radio.closing = false; radio.drive() }
        }
    }

    private func drive() {
        drain()
        guard let s = state, let p = target, !closing, !stopping else { return }
        deadline?.invalidate()
        let position = s.stage == "reads" || s.stage == "upload" ? " · \(s.completed)/110" : ""
        status("Trial \(s.index + 1) of \(s.plan.count) · \(s.stage)\(position)")
        switch s.action {
        case .connect:
            connecting = true
            arm(25) { $0.fail("Connection or service discovery timed out") }
            log("Connecting")
            central.connect(p, options: nil)
        case .idle:
            log("Idle · waiting 15 s")
            arm(15) { radio in radio.state?.idleElapsed(); radio.drive() }
        case .read(let uuid):
            guard let c = chars[uuid] else { fail("Missing \(uuid)", fatal: true); return }
            if s.stage == "access" {
                status("Checking access · complete pairing in macOS if prompted")
                let remaining = 65 - (now - accessStart)
                guard remaining > 0 else { fail("Pairing timed out"); return }
                arm(remaining) { $0.fail("Access timed out") }
            } else {
                arm(10) { $0.fail("Read timed out") }
            }
            log("ATT read \(uuid)")
            sent = now
            p.readValue(for: c)
        case .write(let index, let gap):
            if index == 0 { upload = animation(at: Date()) }
            if index == 0 || gap == 0 { send(index) }
            else { delay(Double(gap) / 1000) { $0.send(index) } }
        case .disconnect: close()
        case .done: finish()
        }
    }

    private func send(_ index: Int) {
        guard let p = target, !closing, !stopping, p.state == .connected,
              let writer = chars["FEE1"], writer.properties.contains(.write),
              p.maximumWriteValueLength(for: .withResponse) >= 16 else {
            fail("Acknowledged writes unavailable", fatal: true)
            return
        }
        log("ATT write FEE1 · packet \(index + 1)/110")
        sent = now
        arm(10) { $0.fail("Write timed out") }
        p.writeValue(upload.subdata(in: index * 16..<(index + 1) * 16), for: writer, type: .withResponse)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard target === p, connecting, !closing else { central.cancelPeripheralConnection(p); return }
        connecting = false
        p.delegate = self
        log("Connected · discovering services")
        p.discoverServices(["FEE0", "F055", "180A"].map(id))
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard target === p else { return }
        connecting = false
        log("Link closed · \(describe(error))")
        if !closing { state?.fail(describe(error)); drain() }
        closing = true
        closed()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard target === p else { return }
        log("Link closed · \(describe(error))")
        if !closing { state?.fail(describe(error)); drain() }
        closing = true
        closed()
    }

    func peripheral(_ p: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        if target === p && !closing { fail("Services changed. Scan again.", fatal: true) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === target, !closing else { return }
        if let error { fail(describe(error)); return }
        let services = p.services ?? []
        pending = Set(["FEE0", "F055", "180A"].map(id))
        guard pending.isSubset(of: Set(services.map(\.uuid))) else { fail("Missing badge services"); return }
        for service in services where pending.contains(service.uuid) {
            let codes: [String]
            switch service.uuid.uuidString {
            case "F055": codes = ["F058", "F056"]
            case "180A": codes = ["2A24", "2A26"]
            default: codes = ["FEE1"]
            }
            log("Service \(service.uuid.uuidString) · discover characteristics")
            p.discoverCharacteristics(codes.map(id), for: service)
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === target, !closing, pending.remove(service.uuid) != nil else { return }
        if let error { fail(describe(error)); return }
        for c in service.characteristics ?? [] {
            let key = c.uuid.uuidString
            let owner = ["F058":"F055", "F056":"F055", "FEE1":"FEE0", "2A24":"180A", "2A26":"180A"]
            guard owner[key] == service.uuid.uuidString else { continue }
            if key == "F058" && (!c.properties.contains(.read) ||
                !c.properties.intersection([.write, .writeWithoutResponse]).isEmpty) {
                fail("Unsupported security characteristic", fatal: true)
                return
            }
            log("Characteristic \(key) · properties \(c.properties.rawValue)")
            chars[key] = c
        }
        if pending.isEmpty {
            state?.connected()
            accessStart = now
            drive()
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        let uuid = c.uuid.uuidString
        guard p === target, !closing, chars[uuid] === c, state?.action == .read(uuid) else { return }
        if let e = error as NSError? {
            if state?.stage == "access", e.domain == CBATTErrorDomain, [5,15].contains(e.code),
               now - accessStart < 60 {
                log("Access pending · ATT \(e.code)")
                delay(now - accessStart < 4 ? 1 : 3) { $0.drive() }
            } else { fail(describe(e)) }
            return
        }
        guard let value = c.value else { fail("Empty read"); return }
        if state?.stage == "reads" { latency("read F058") }
        else { log("ATT reply \(uuid) · \(value.count) bytes · \(Int((now - sent)*1000)) ms") }
        state?.value(value)
        drive()
    }

    private func latency(_ kind: String) {
        log("ATT \(kind) \((state?.completed ?? 0) + 1)/110 · \(Int((now - sent) * 1000)) ms")
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        guard p === target, !closing, chars["FEE1"] === c, case .write = state?.action else { return }
        if let error { fail(describe(error)); return }
        latency("ack")
        state?.acknowledged()
        drive()
    }
}
