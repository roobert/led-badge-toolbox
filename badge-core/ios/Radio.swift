import CoreBluetooth
import SwiftUI

enum BadgeTask { case stream, upload }

/// Armed only after the badge acknowledges entry into streaming mode.
struct StreamRecovery {
    private(set) var armed = false
    private var failures = 0

    mutating func started() {
        armed = true
        failures = 0
    }

    mutating func stop() {
        self = StreamRecovery()
    }

    func canRetry(_ error: Error?) -> Bool {
        guard armed else { return false }
        guard let error = error as NSError? else { return true }
        guard error.domain == CBErrorDomain, let code = CBError.Code(rawValue: error.code) else { return false }
        switch code {
        case .unknown, .notConnected, .operationCancelled, .connectionTimeout, .peripheralDisconnected,
             .connectionFailed, .connectionLimitReached: return true
        default: return false
        }
    }

    // Core Bluetooth holds a pending connection while out of range. Back off
    // only when a request actually fails or the link drops during setup.
    mutating func nextDelay() -> TimeInterval {
        defer { failures = min(failures + 1, 6) }
        return failures == 0 ? 0 : min(30, Double(1 << (failures - 1)))
    }
}

struct BadgeBattery: Equatable {
    static let service = CBUUID(string: "180F")
    static let level = CBUUID(string: "2A19")
    let percent: Int
    let measuredAt: Date

    init?(_ bytes: Data?, now: Date = Date()) {
        guard let bytes, bytes.count == 1, let value = bytes.first, value <= 100 else { return nil }
        percent = Int(value)
        measuredAt = now
    }

    func isRecent(at date: Date = Date()) -> Bool {
        (0..<900).contains(date.timeIntervalSince(measuredAt))
    }

    var symbol: String {
        switch percent {
        case 0...10: "battery.0percent"
        case 11...37: "battery.25percent"
        case 38...62: "battery.50percent"
        case 63...87: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

/// The manager and every peripheral delegate run on the main queue.
final class Radio: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published private(set) var badges: [BadgeLink] = []
    @Published private(set) var scanning = false
    @Published private(set) var notice = "Switch on Bluetooth on the badge, then scan."
    private var central: CBCentralManager?
    private var scanTimer: Timer?
    private var pendingScan = false
    // Two badges can share a name. Keep recent readings in memory by peripheral ID.
    private var recentBattery = [UUID: BadgeBattery]()
    let task: BadgeTask

    init(_ task: BadgeTask) {
        self.task = task
    }

    func scan() {
        pendingScan = true
        if let central { centralManagerDidUpdateState(central) }
        else { central = CBCentralManager(delegate: self, queue: .main) }
    }

    func stopScan() {
        pendingScan = false
        scanTimer?.invalidate()
        if central?.isScanning == true { central?.stopScan() }
        scanning = false
        if central?.state == .poweredOn {
            notice = badges.isEmpty ? "No badges found. Check the badge’s Bluetooth menu." :
                "For a new pairing, select Pair New on the badge and enter its code when iOS asks."
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            guard pendingScan else {
                notice = "Bluetooth is ready. Tap Scan to discover badges."
                return
            }
            pendingScan = false
            for badge in badges where badge.phase == .idle {
                recentBattery[badge.id] = badge.battery
            }
            recentBattery = recentBattery.filter { $0.value.isRecent() }
            badges.removeAll { $0.phase == .idle }
            scanning = true
            notice = "Looking for nearby badges…"
            central.scanForPeripherals(withServices: BadgeScanServices())
            scanTimer?.invalidate()
            scanTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in
                self?.stopScan()
            }
            return
        case .unknown, .resetting:
            notice = "Waiting for Bluetooth…"
            return
        case .unauthorized: notice = "Allow Bluetooth access in Settings to use your badge."
        case .poweredOff: notice = "Turn on Bluetooth to find badges."
        default: notice = "Bluetooth is unavailable here. Use an iPhone or iPad to connect."
        }
        stopScan()
        for link in badges { link.radioUnavailable() }
        badges.removeAll()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard scanning else { return }
        let existing = find(peripheral)
        let link = existing ?? BadgeLink(peripheral, central: central, task: task,
                                         lastBattery: recentBattery[peripheral.identifier])
        link.name = BadgeName(peripheral, advertisementData, existing?.name) ?? "Badge"
        link.signal = RSSI.intValue == 127 ? nil : RSSI.intValue
        if existing == nil { badges.append(link) }
    }

    private func find(_ peripheral: CBPeripheral) -> BadgeLink? {
        badges.first { $0.id == peripheral.identifier }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        find(peripheral)?.connected()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        find(peripheral)?.disconnected(error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        find(peripheral)?.disconnected(error)
    }
}

final class BadgeLink: NSObject, ObservableObject, Identifiable, CBPeripheralDelegate {
    enum Phase { case idle, checkingBattery, connecting, reconnecting, access, verifying, ready, sending, live, stopping, closing }
    let id: UUID
    let task: BadgeTask
    @Published var name = "Badge"
    @Published var signal: Int?
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var status = "Available"
    @Published private(set) var completed = 0
    @Published private(set) var total = 0
    @Published private(set) var security = ""
    @Published private(set) var battery: BadgeBattery?
    private let device: CBPeripheral
    private weak var central: CBCentralManager?
    private var deadline: Timer?
    private var retry: Timer?
    private var stream: BadgeStream?
    private var job: Data?
    private var writer, reply, access, model: CBCharacteristic?
    private var pendingServices = Set<CBUUID>()
    private var readingBattery = false
    private var recovery = StreamRecovery()
    var reconnecting: Bool { recovery.armed && phase != .live }

    init(_ device: CBPeripheral, central: CBCentralManager, task: BadgeTask, lastBattery: BadgeBattery? = nil) {
        self.device = device
        self.central = central
        self.task = task
        battery = lastBattery
        id = device.identifier
        super.init()
    }

    private func timeout(_ seconds: TimeInterval) {
        deadline?.invalidate()
        deadline = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            switch phase {
            case .checkingBattery: close("Battery check timed out.")
            case .access: close("Pairing timed out. Select Pair New and reconnect.")
            default: close("Timed out. Check the badge and reconnect.", retryStream: recovery.armed)
            }
        }
    }

    func connect(batteryOnly: Bool = false) {
        guard phase == .idle, central?.state == .poweredOn else { return }
        phase = batteryOnly ? .checkingBattery : .connecting
        status = batteryOnly ? "Checking battery…" : "Connecting…"
        completed = 0
        total = 0
        security = ""
        device.delegate = self
        timeout(15)
        central?.connect(device)
    }

    func connected() {
        if phase == .closing || phase == .idle {
            // A successful connection may race with Stop.
            central?.cancelPeripheralConnection(device)
            return
        }
        if phase == .reconnecting {
            retry?.invalidate()
            phase = .connecting
            timeout(15)
        }
        if phase == .checkingBattery {
            device.discoverServices([BadgeBattery.service])
            return
        }
        guard phase == .connecting else { return }
        status = "Finding badge services…"
        var services = ["F055", "180A"]
        if task == .upload { services.append("FEE0") }
        pendingServices = Set(services.map { CBUUID(string: $0) })
        // Battery information is optional and must never gate access or uploads.
        device.discoverServices(Array(pendingServices) + [BadgeBattery.service])
    }

    func refreshBattery() {
        guard phase == .ready || phase == .live || phase == .checkingBattery, !readingBattery else { return }
        readingBattery = true
        guard let service = device.services?.first(where: { $0.uuid == BadgeBattery.service }) else {
            return finishBatteryRead(nil)
        }
        if service.characteristics?.contains(where: { $0.uuid == BadgeBattery.level }) == true {
            readBattery(from: service, error: nil)
        } else {
            device.discoverCharacteristics([BadgeBattery.level], for: service)
        }
    }

    private func readBattery(from service: CBService, error: Error?) {
        guard readingBattery else { return }
        guard error == nil, let level = service.characteristics?.first(where: {
            $0.uuid == BadgeBattery.level && $0.properties.contains(.read)
        }) else { return finishBatteryRead(nil) }
        device.readValue(for: level)
    }

    private func finishBatteryRead(_ result: BadgeBattery?) {
        guard readingBattery else { return }
        readingBattery = false
        battery = result
        if phase == .checkingBattery {
            close(result == nil ? "Battery unavailable" : "Available")
        }
    }

    func stop() {
        guard phase != .idle && phase != .stopping else { return }
        if phase == .closing {
            if reconnecting {
                recovery.stop()
                status = "Stopped"
            }
            return
        }
        recovery.stop()
        if let stream, stream.busy {
            phase = .stopping
            status = "Restoring playback…"
            stream.stop()
        } else {
            close(phase == .sending ? "Upload interrupted. Check the badge." : "Disconnected")
        }
    }

    private func clear() {
        deadline?.invalidate()
        retry?.invalidate()
        pendingServices.removeAll()
        device.delegate = nil
        writer = nil
        reply = nil
        model = nil
        access = nil
        readingBattery = false
        job = nil
        stream = nil
        security = ""
    }

    private func failure(_ message: String) -> String {
        phase == .sending ? "\(completed)/\(total) acknowledged. \(message)" : message
    }

    private func close(_ message: String, retryStream: Bool = false) {
        if !retryStream { recovery.stop() }
        status = recovery.armed ? "Reconnecting…" : failure(message)
        phase = .closing
        clear()
        if device.state == .disconnected { disconnected(nil) }
        else { central?.cancelPeripheralConnection(device) }
    }

    private func bluetoothFailure(_ error: Error) {
        close(error.localizedDescription, retryStream: recovery.canRetry(error))
    }

    func radioUnavailable() {
        recovery.stop()
        disconnected(nil)
    }

    func disconnected(_ error: Error?) {
        if recovery.canRetry(error), central?.state == .poweredOn {
            clear()
            let delay = recovery.nextDelay()
            phase = .reconnecting
            if delay == 0 {
                reconnect()
            } else {
                status = "Reconnecting in \(Int(delay)) s…"
                retry = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                    self?.reconnect()
                }
            }
            return
        }
        let reportFailure = phase != .idle && (phase != .closing || reconnecting)
        recovery.stop()
        if reportFailure {
            status = failure(error?.localizedDescription ?? "Connection lost.")
        }
        clear()
        phase = .idle
    }

    private func reconnect() {
        guard phase == .reconnecting, recovery.armed, let central, central.state == .poweredOn else { return }
        status = "Reconnecting…"
        completed = 0
        device.delegate = self
        // No foreground timer or scan needed. Start the setup deadline on didConnect.
        central.connect(device)
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        close("Badge services changed. Reconnect to verify the badge.")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if phase == .checkingBattery {
            if let error { return close(error.localizedDescription) }
            return refreshBattery()
        }
        guard phase == .connecting else { return }
        if let error { return bluetoothFailure(error) }
        let services = peripheral.services ?? []
        guard pendingServices.isSubset(of: services.map(\.uuid)) else {
            return close("Badge services missing. Check the installed firmware.")
        }
        for service in services where pendingServices.contains(service.uuid) {
            let ids: [String]
            switch service.uuid.uuidString {
            case "F055": ids = task == .stream ? ["F056", "F057", "F058"] : ["F058"]
            case "FEE0": ids = ["FEE1"]
            default: ids = ["2A24"]
            }
            peripheral.discoverCharacteristics(ids.map { CBUUID(string: $0) }, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if service.uuid == BadgeBattery.service {
            readBattery(from: service, error: error)
            return
        }
        guard phase == .connecting, pendingServices.remove(service.uuid) != nil else { return }
        if let error { return bluetoothFailure(error) }
        for c in service.characteristics ?? [] {
            switch (service.uuid.uuidString, c.uuid.uuidString) {
            case ("F055", "F058") where BadgeSecurityCharacteristic(c): access = c
            case ("F055", "F056") where c.properties.contains(.notify): reply = c
            case ("F055", "F057") where task == .stream && c.properties.contains(.write): writer = c
            case ("FEE0", "FEE1") where task == .upload && c.properties.contains(.write): writer = c
            case ("180A", "2A24") where c.properties.contains(.read): model = c
            default: break
            }
        }
        guard pendingServices.isEmpty else { return }
        guard let access, model != nil, writer != nil, task == .upload || reply != nil,
              peripheral.maximumWriteValueLength(for: .withResponse) >= (task == .stream ? 89 : 16)
        else { return close("This firmware doesn’t support the required badge protocol.") }
        phase = .access
        status = "Checking access. Pair in iOS if prompted."
        timeout(65)
        peripheral.readValue(for: access)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard phase != .closing && phase != .idle && phase != .reconnecting else { return }
        if c.uuid == BadgeBattery.level {
            finishBatteryRead(error == nil ? BadgeBattery(c.value) : nil)
            return
        }
        if phase == .access, c === access, let problem = error as NSError?,
           problem.domain == CBATTErrorDomain, [5, 15].contains(problem.code) {
            // Retry only the access read, under the original pairing deadline.
            status = "Waiting for pairing. Enter the badge code when iOS asks."
            retry?.invalidate()
            retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
                guard let self, phase == .access, let access else { return }
                device.readValue(for: access)
            }
            return
        }
        if let error { return bluetoothFailure(error) }
        guard let data = c.value else { return close("Missing badge response.") }
        if phase == .access, c === access, let model {
            switch BadgeReadSecurity(data).rawValue {
            case 0: security = "Open"
            case 1: security = "Paired"
            default: return close("Unrecognized badge access mode.")
            }
            retry?.invalidate()
            phase = .verifying
            status = "Checking badge model…"
            timeout(10)
            peripheral.readValue(for: model)
        } else if phase == .verifying, c === model {
            guard let name = String(data: data, encoding: .utf8), BadgeModelSupported(name) else {
                return close("Unsupported badge model.")
            }
            // A reading from the previous connection must not appear as current.
            battery = nil
            if task == .stream, let reply {
                status = "Enabling stream replies…"
                peripheral.setNotifyValue(true, for: reply)
            } else {
                deadline?.invalidate()
                phase = .ready
                status = "\(name) ready"
            }
        } else if c === reply, let stream, stream.awaiting {
            guard data.count == 1, let byte = data.first else { return close("Invalid stream reply.") }
            stream.result(byte)
            updateStream()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic,
                    error: Error?) {
        guard c === reply else { return }
        if let error { return bluetoothFailure(error) }
        guard c.isNotifying else { return close("Cannot receive stream results.") }
        guard phase == .verifying else { return }
        let stream = BadgeStream()
        self.stream = stream
        stream.write = { [weak self] data in
            guard let self, let writer, let data else { return }
            timeout(6)
            device.writeValue(data, for: writer, type: .withResponse)
        }
        stream.finished = { [weak self] message in self?.close(message ?? "Playback restored") }
        status = "Starting stream…"
        stream.start()
    }

    private func updateStream() {
        guard let stream else { return }
        if !stream.awaiting { deadline?.invalidate() }
        if stream.active && phase != .stopping {
            if phase != .live {
                recovery.started()
                phase = .live
            }
            completed = Int(stream.delivered)
            status = "Live · \(completed) frames"
        }
    }

    func offer(_ frame: Data) {
        if phase == .live { stream?.offer(frame) }
    }

    func upload(_ payload: Data, now: Date = Date()) {
        guard phase == .ready, task == .upload, writer != nil,
              payload.count >= 64, payload.count.isMultiple(of: 16) else { return }
        var packets = payload
        let date = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        packets.replaceSubrange(41..<44, with: [date.hour, date.minute, date.second].map { UInt8($0 ?? 0) })
        job = packets
        phase = .sending
        completed = 0
        total = packets.count / 16
        writeNext()
    }

    private func writeNext() {
        guard let job, let writer else { return }
        if completed == total {
            deadline?.invalidate()
            self.job = nil
            phase = .ready
            status = "Sent · \(total) packets acknowledged"
            return
        }
        let offset = completed * 16
        status = "\(completed) of \(total) packets acknowledged"
        timeout(10)
        device.writeValue(job.subdata(in: offset..<(offset + 16)), for: writer, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        guard c === writer else { return }
        if let error { return bluetoothFailure(error) }
        if let stream {
            stream.ack()
            updateStream()
        } else if phase == .sending {
            completed += 1
            writeNext()
        }
    }
}
