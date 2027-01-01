import Foundation

enum Trial: Equatable {
    case idle, reads, upload(Int), history

    var title: String {
        switch self {
        case .idle: return "Idle 15 s"
        case .reads: return "110 access reads"
        case .upload(let ms): return "110 writes · \(ms) ms gap"
        case .history: return "Collect final badge history"
        }
    }


}

// Same 16-byte legacy packet format as Studio. 28 frames of a moving bar,
// 154 chunks, 1,758 bytes padded to 110 acknowledged writes.
func animation(at date: Date) -> Data {
    var bytes = Data(repeating: 0, count: 1760)
    bytes.replaceSubrange(0..<4, with: "wang".utf8)
    bytes[8] = 0x75
    bytes[17] = 154
    let time = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
    bytes[41] = UInt8(time.hour!)
    bytes[42] = UInt8(time.minute!)
    bytes[43] = UInt8(time.second!)
    for frame in 0..<28 {
        for x in 0..<3 {
            let column = frame * 44 + frame * 41 / 27 + x
            for y in 1...9 { bytes[64 + column / 8 * 11 + y] |= 128 >> (column % 8) }
        }
    }
    return bytes
}

// F056 returns one frame per read on the two instrumented RAM-only builds.
// The completed link is frozen, so decoding never drains the active event ring.
struct History {
    private var sequence: Int?
    private var total = 0
    private var next = 0

    mutating func decode(_ data: Data) -> (String, Bool)? {
        let b = Array(data)
        guard b.count == 20, b[0] == 0xb1, b[4] <= 48 else { return nil }
        func word(_ i: Int) -> Int { Int(b[i]) | (Int(b[i + 1]) << 8) }
        let id = word(1), count = Int(b[4])
        guard Int(b[3]) == next, sequence == nil || (sequence == id && count == total) else { return nil }
        sequence = id
        total = count
        let live = String(format: "live=0x%02X", b[7])
        if count == 0 { return next == 0 ? ("no prior connection \(live)", true) : nil }
        guard next < count else { return nil }
        let tick = word(8) | word(10) << 16
        let a = word(12), v = word(14), c = word(16), d = word(18)
        let event: String
        switch b[5] {
        case 1, 2: event = "\(b[5] == 1 ? "connect" : "update") interval=\(a) latency=\(v) timeout=\(c)"
        case 3: event = String(format: "request result=%02X", a)
        case 4: event = String(format: "pair state=%02X status=%02X", a, v)
        case 5: event = "security"
        case 6: event = "access reads=\(a)"
        case 7: event = "upload received=\(a) result=\(Int16(bitPattern: UInt16(v)))"
        case 8: event = String(format: "library code=%02X status=%04X%04X", a, c, v)
        case 9: event = "memory tmos=\(a) stack=\(v) heap=\(c) failures=\(d)"
        case 10: event = String(format: "end reason=%02X packets=%d reads=%d overwritten=%d", a, v, c, d)
        default: return nil
        }
        next += 1
        let flags = String(format: "%02X", b[6])
        return ("badge link=\(id) tick=\(tick) flags=0x\(flags) \(event) \(live)", next == count)
    }
}

enum Action: Equatable {
    case connect, read(String), idle, write(Int, Int), disconnect, done
}

// Only the radio adapter owns callbacks and deadlines. The suite cannot issue
// another packet until the adapter reports success for the outstanding one.
struct Suite {
    private(set) var plan: [Trial]
    private(set) var index = 0
    private(set) var passed = 0
    private(set) var failed = 0
    private(set) var completed = 0
    private(set) var mode: UInt8?
    private(set) var firmware: String?
    private(set) var stage = "connect"
    private(set) var action = Action.connect
    private(set) var messages: [String] = []
    private var history = History()
    private var ready = false
    private var abort = false
    private var trace: Bool { ["(C) TRACE-2.13", "(C) REF-2.13"].contains(firmware ?? "") }
    private var trial: Trial { plan[index] }

    init(plan: [Trial]) {
        precondition(!plan.isEmpty)
        self.plan = plan
        messages.append("Trial 1 · \(trial.title)")
    }

    mutating func takeMessages() -> [String] {
        defer { messages.removeAll(keepingCapacity: true) }
        return messages
    }

    private mutating func read(_ uuid: String, _ label: String) {
        stage = label
        action = .read(uuid)
    }

    mutating func connected() {
        read("F058", "access")
    }

    private mutating func begin() {
        ready = true
        switch trial {
        case .idle: stage = "idle"; action = .idle
        case .reads: read("F058", "reads")
        case .upload(let ms): stage = "upload"; action = .write(0, ms)
        case .history: finish()
        }
    }

    mutating func idleElapsed() { read("F058", "idle check") }

    mutating func value(_ data: Data) {
        switch action {
        case .read("F058"):
            guard data.count == 1, let byte = data.first, byte == 0x10 || byte == 0x11,
                  mode == nil || mode == byte else {
                fail("Unknown or changed access mode", fatal: true)
                return
            }
            mode = byte
            if !ready {
                messages.append(byte == 0x11 ? "Paired access granted" : "Open access granted")
                read("2A24", "model")
            } else if trial == .idle {
                finish()
            } else {
                completed += 1
                if completed == 110 { finish() }
            }
        case .read("2A24"):
            guard String(data: data, encoding: .utf8) == "BM1144-C" else {
                fail("Unexpected badge model", fatal: true)
                return
            }
            read("2A26", "firmware")
        case .read("2A26"):
            guard let name = String(data: data, encoding: .utf8), !name.isEmpty,
                  firmware == nil || firmware == name else {
                fail("Missing or changed firmware", fatal: true)
                return
            }
            firmware = name
            messages.append("Firmware \(name)")
            if trace {
                if plan.last != .history { plan.append(.history) }
                read("F056", "previous link")
            } else if trial == .history {
                fail("History requires TRACE or REF firmware", fatal: true)
            } else {
                begin()
            }
        case .read("F056"):
            guard let (event, last) = history.decode(data) else {
                fail("Invalid diagnostic frame", fatal: true)
                return
            }
            messages.append(event)
            if last { begin() }
        default: break
        }
    }

    mutating func acknowledged() {
        guard case .write(_, let gap) = action else { return }
        completed += 1
        if completed == 110 { finish() }
        else { action = .write(completed, gap) }
    }

    private mutating func finish() {
        if trial != .history || plan.count == 1 { passed += 1 }
        messages.append("PASS · \(trial.title)")
        action = .disconnect
    }

    mutating func fail(_ reason: String, fatal: Bool = false) {
        guard action != .disconnect, action != .done else { return }
        let count = stage == "reads" || stage == "upload" ? " \(completed)/110 completed" : ""
        messages.append("FAIL · \(trial.title) · \(stage)\(count) · \(reason)")
        failed += 1
        abort = fatal || !ready
        action = .disconnect
    }

    mutating func disconnected() {
        guard action == .disconnect else { return }
        index += 1
        if abort || index == plan.count {
            messages.append("\(abort ? "Stopped" : "Finished") · \(passed) passed · \(failed) failed")
            action = .done
            return
        }
        completed = 0
        ready = false
        history = History()
        stage = "connect"
        action = .connect
        messages.append("Trial \(index + 1) · \(trial.title)")
    }
}
