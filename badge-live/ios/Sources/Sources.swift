import CoreBluetooth
import SwiftUI

enum Feed: String, CaseIterable, Identifiable {
    case clock = "Clock", message = "Live text", countdown = "Countdown", stopwatch = "Stopwatch"
    case location = "Coordinates", nearby = "Strongest Bluetooth", cycle = "Cycle"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .clock: "clock"
        case .message: "text.alignleft"
        case .countdown: "timer"
        case .stopwatch: "stopwatch"
        case .location: "location"
        case .nearby: "antenna.radiowaves.left.and.right"
        case .cycle: "repeat"
        }
    }
}

enum LineStyle: String, CaseIterable {
    case large = "Large", small = "Small", double = "Two lines"
}

struct Stopwatch {
    var started: TimeInterval?
    var previous: TimeInterval = 0

    func seconds(_ time: TimeInterval) -> TimeInterval {
        previous + (started.map { max(0, time - $0) } ?? 0)
    }

    mutating func toggle(_ time: TimeInterval) {
        if started == nil { started = time }
        else {
            previous = seconds(time)
            started = nil
        }
    }

    static func label(_ value: TimeInterval) -> String {
        let seconds = max(0, Int(value))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

enum LiveRenderer {
    static func rows(_ value: String, style: LineStyle) -> [String] {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard style == .double else {
            return [Pixels.ascii(trimmed.replacingOccurrences(of: "|", with: " "))]
        }
        if let separator = trimmed.firstIndex(of: "|") {
            let lower = trimmed[trimmed.index(after: separator)...]
            return [Pixels.ascii(String(trimmed[..<separator])),
                    Pixels.ascii(lower.replacingOccurrences(of: "|", with: " "))]
        }
        let line = Pixels.ascii(trimmed)
        let midpoint = line.count / 2
        let spaces = line.indices.filter { line[$0] == " " }
        func distanceToMiddle(_ index: String.Index) -> Int {
            abs(line.distance(from: line.startIndex, to: index) - midpoint)
        }
        if let split = spaces.min(by: { distanceToMiddle($0) < distanceToMiddle($1) }) {
            return [String(line[..<split]), String(line[line.index(after: split)...])]
        }
        if line.count > Pixels.width / 4 {
            return [String(line.prefix(midpoint)), String(line.dropFirst(midpoint))]
        }
        return [line]
    }

    static func frame(_ value: String, style: LineStyle, time: TimeInterval,
                      clock: Bool = false) -> Data {
        let displayWidth = Int32(Pixels.width)
        var cols = [Column](repeating: 0, count: Pixels.width)
        if clock && style == .large {
            var x: Int32 = 1
            for character in value.prefix(8) {
                if character == ":" {
                    pixel(&cols, x, 4)
                    pixel(&cols, x, 7)
                    x += 3
                } else {
                    text(&cols, x, 2, String(character))
                    x += 6
                }
            }
        } else {
            let lines = rows(value, style: style)
            for (index, line) in lines.enumerated() where !line.isEmpty {
                let count = Int32(line.utf8.count)
                let wide = small_width(line, count)
                let compact = wide - 1 > displayWidth && count <= displayWidth / 4
                let width = (style == .large ? 6 * count : compact ? 4 * count : wide) - 1
                let scroll = width > displayWidth
                var x = scroll ? -Int32(Int(time * 10) % Int(width + 8)) : (displayWidth - width) / 2
                for _ in 0..<(scroll ? 2 : 1) {
                    if style == .large {
                        text(&cols, x, 2, line)
                    } else {
                        let y: Int32 = lines.count == 2 ? Int32(index * 6) : 3
                        small_at(&cols, x, y, line, count, compact ? 0 : 1)
                    }
                    x += width + 8
                }
            }
        }
        return cols.withUnsafeBytes { Data($0) }
    }
}

final class Nearby: NSObject, CBCentralManagerDelegate, ObservableObject {
    var onUpdate: (() -> Void)?
    private struct Signal {
        var name: String?
        var dbm: Int
        var seen: TimeInterval
    }

    private var central: CBCentralManager?
    private var samples = [UUID: Signal]()
    private var available = false

    func setActive(_ active: Bool) {
        if !active {
            if central?.isScanning == true { central?.stopScan() }
            central?.delegate = nil
            central = nil
            samples.removeAll()
            available = false
        } else if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        available = central.state == .poweredOn
        guard available else {
            samples.removeAll()
            return
        }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard RSSI.intValue < 0 && RSSI.intValue >= -127 else { return }
        let id = peripheral.identifier
        let actual = CleanBluetoothName(advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? samples[id]?.name ?? CleanBluetoothName(peripheral.name)
        samples[id] = Signal(name: actual, dbm: RSSI.intValue, seen: LiveTime.now)
        onUpdate?()
    }

    func value(time: TimeInterval, includeUnnamed: Bool, two: Bool) -> String {
        guard available else { return "BLUETOOTH|OFF" }
        samples = samples.filter { time - $0.value.seen < 8 }
        guard let best = samples.lazy.filter({ includeUnnamed || $0.value.name != nil })
            .max(by: { $0.value.dbm < $1.value.dbm }) else { return "SCANNING" }
        let label = best.value.name?.replacingOccurrences(of: "|", with: " ")
            ?? String(best.key.uuidString.prefix(6))
        return two ? "\(label)|\(best.value.dbm) DBM" : label
    }
}
