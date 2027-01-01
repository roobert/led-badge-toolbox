import AppKit

@main
struct Tests {
    static func access(_ suite: inout Suite, mode: UInt8 = 0x11, name: String = "(C) MINI-1.70") {
        precondition(suite.action == .connect)
        suite.connected()
        precondition(suite.action == .read("F058"))
        suite.value(Data([mode]))
        precondition(suite.action == .read("2A24"))
        suite.value(Data("BM1144-C".utf8))
        precondition(suite.action == .read("2A26"))
        suite.value(Data(name.utf8))
    }

    static func testEventFilters() {
        _ = NSApplication.shared
        let log = EventLog()
        let entries = ["Connecting", "ATT read", "badge status", "PASS", "Error"]
        let changed = Notification(name: NSControl.textDidChangeNotification)
        for entry in entries { log.record(entry) }
        precondition(log.counter.stringValue == "5 of 5 events")
        for (index, entry) in entries.enumerated() {
            log.category.selectItem(at: index + 1)
            log.controlTextDidChange(changed)
            precondition(log.counter.stringValue == "1 of 5 events")
            precondition(log.output.string.contains(entry))
        }
        log.search.stringValue = "read"
        log.controlTextDidChange(changed)
        precondition(log.counter.stringValue == "0 of 5 events")
        log.category.selectItem(at: 0)
        log.controlTextDidChange(changed)
        log.record("ATT READ")
        precondition(log.counter.stringValue == "2 of 6 events")
    }

    static func main() {
        testEventFilters()
        for mode: UInt8 in [0x10, 0x11] {
            var s = Suite(plan: [.idle, .reads])
            access(&s, mode: mode)
            precondition(s.action == .idle)
            s.idleElapsed()
            s.value(Data([mode]))
            precondition(s.action == .disconnect)
            s.disconnected()
            access(&s, mode: mode)
            for i in 0..<110 {
                precondition(s.action == .read("F058") && s.completed == i)
                s.value(Data([mode]))
            }
            s.disconnected()
            precondition(s.passed == 2 && s.failed == 0 && s.action == .done)
        }

        for limit in [0, 4, 63, 75, 79, 110] {
            var s = Suite(plan: [.upload(0), .upload(30), .upload(100)])
            for gap in [0, 30, 100] {
                access(&s)
                for i in 0..<limit {
                    precondition(s.action == .write(i, gap))
                    s.acknowledged()
                }
                if limit < 110 { s.fail("CB 6") }
                precondition(s.action == .disconnect && s.completed == limit)
                s.acknowledged()
                precondition(s.completed == limit)
                s.disconnected()
            }
            precondition(s.action == .done && s.passed + s.failed == 3 && s.passed == (limit == 110 ? 3 : 0))
        }
        let bytes = animation(at: Date())
        precondition(bytes.count == 110 * 16 && bytes.starts(with: "wang".utf8) && bytes[4] == 0)
        precondition(bytes[17] == 154 && bytes[8] == 0x75 && bytes[1759] == 0)
        precondition(bytes.dropFirst(64).reduce(0) { $0 + $1.nonzeroBitCount } == 28 * 3 * 9)
        try! bytes.write(to: URL(fileURLWithPath: "build/test-animation.bin"))
        var invalid = Suite(plan: [.upload(0)])
        invalid.connected()
        invalid.value(Data([0x01]))
        invalid.disconnected()
        precondition(invalid.action == .done && invalid.failed == 1)
        var wrong = Suite(plan: [.upload(0)])
        wrong.connected()
        wrong.value(Data([0x11]))
        wrong.value(Data("other".utf8))
        precondition(wrong.action == .disconnect && wrong.failed == 1)
        var changed = Suite(plan: [.reads, .upload(0)])
        access(&changed)
        changed.value(Data([0x10]))
        changed.disconnected()
        precondition(changed.action == .done && changed.failed == 1)
        var history = Suite(plan: [.reads])
        access(&history, name: "(C) REF-2.13")
        precondition(history.action == .read("F056"))
        var frame = Data(repeating: 0, count: 20)
        frame[0] = 0xb1
        history.value(frame)
        precondition(history.action == .read("F058"))
        history.fail("CB 6")
        history.disconnected()
        access(&history, name: "(C) REF-2.13")
        frame[1] = 2
        frame[4] = 1
        frame[5] = 10
        frame[12] = 0x3d
        frame[14] = 75
        history.value(frame)
        precondition(history.messages.contains { $0.contains("reason=3D packets=75") })
        history.disconnected()
        precondition(history.action == .done)
        var decoder = History()
        precondition(decoder.decode(Data()) == nil)
        frame[4] = 2
        precondition(decoder.decode(frame)?.1 == false && decoder.decode(frame) == nil)
        if let path = ProcessInfo.processInfo.environment["FIRMWARE_TRACE"] {
            let bytes = try! Data(contentsOf: URL(fileURLWithPath: path))
            precondition(!bytes.isEmpty && bytes.count % 20 == 0)
            var capture = Suite(plan: [.history])
            access(&capture, name: "(C) TRACE-2.13")
            for offset in stride(from: 0, to: bytes.count, by: 20) {
                precondition(capture.action == .read("F056"))
                capture.value(bytes.subdata(in: offset..<(offset+20)))
            }
            capture.disconnected()
            precondition(capture.action == .done && capture.passed == 1)
            precondition(capture.messages.contains { $0.contains("reason=3D packets=75 reads=1") })
            precondition(capture.messages.contains { $0.contains("code=85 status=00000005") })
            precondition(capture.messages.contains { $0.contains("flags=0x0F") })
            print("Decoded real simulator journal, including status, encryption flags and termination")
        }
        print("Open and paired reads, idle, disconnects, three upload speeds, access checks and history passed")
    }
}
