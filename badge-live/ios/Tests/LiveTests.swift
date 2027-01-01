import XCTest
import CoreLocation
@testable import BadgeLive

final class LiveTests: XCTestCase {
    func testBatteryReadingsAndRecency() throws {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        for value in 0...100 {
            let battery = try XCTUnwrap(BadgeBattery(Data([UInt8(value)]), now: now))
            XCTAssertEqual(battery.percent, value)
            XCTAssertTrue(battery.isRecent(at: now.addingTimeInterval(899)))
            XCTAssertFalse(battery.isRecent(at: now.addingTimeInterval(900)))
            XCTAssertFalse(battery.isRecent(at: now.addingTimeInterval(-1)))
        }
        XCTAssertNil(BadgeBattery(nil))
        XCTAssertNil(BadgeBattery(Data()))
        XCTAssertNil(BadgeBattery(Data([101])))
        XCTAssertNil(BadgeBattery(Data([255])))
        XCTAssertNil(BadgeBattery(Data([90, 0])))
    }

    func testStreetLineOmitsCityAndRejectsLocalityOnlyResults() {
        XCTAssertEqual(StreetLookup.streetLine("19 W 33rd St, New York", city: "New York",
                                                context: "New York, NY"), "19 W 33rd St")
        XCTAssertEqual(StreetLookup.streetLine("Karlstraße 3", city: "Berlin", context: nil), "Karlstraße 3")
        XCTAssertNil(StreetLookup.streetLine("Paris", city: "Paris", context: nil))
        XCTAssertNil(StreetLookup.streetLine(nil, city: nil, context: nil))
    }

    func testAddressLayouts() {
        let point = CLLocationCoordinate2D(latitude: 51.12345, longitude: -0.12345)
        let street = "14 Example Street"
        let pair = "51.12345|-0.12345"
        for mode in LocationDisplay.allCases {
            XCTAssertEqual(mode.display(point, street: nil, elapsed: 9).0, pair)
        }
        XCTAssertEqual(LocationDisplay.coordinates.display(point, street: street, elapsed: 8).0, pair)
        let (split, time) = LocationDisplay.split.display(point, street: street, elapsed: 1)
        XCTAssertEqual(split, "51.12345 -0.12345|14 Example Street")
        let frame = LiveRenderer.frame(split, style: .double, time: time)
        XCTAssertTrue((0..<44).contains { Pixels.lit(frame, $0, 0) })
        XCTAssertFalse((0..<44).contains { Pixels.lit(frame, $0, 5) })
        XCTAssertTrue((0..<44).contains { Pixels.lit(frame, $0, 10) })
        XCTAssertNotEqual(frame, LiveRenderer.frame(split, style: .double, time: 2))
        let mode = LocationDisplay.alternate
        XCTAssertEqual(mode.display(point, street: street, elapsed: 5.9).0, pair)
        XCTAssertEqual(mode.display(point, street: street, elapsed: 6).0, street)
        XCTAssertEqual(mode.display(point, street: street, elapsed: 12).0, pair)
        let long = String(repeating: "W", count: 40)
        XCTAssertEqual(mode.display(point, street: long, elapsed: 13).0, long)
    }

    func testStreetRequestLimits() {
        func point(_ latitude: Double, accuracy: Double = 10) -> CLLocation {
            CLLocation(coordinate: .init(latitude: latitude, longitude: 1),
                       altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 10, timestamp: Date())
        }
        let start = point(52)
        let moved = point(52.001)
        XCTAssertTrue(StreetLookup.shouldRequest(start, last: nil, elapsed: .infinity, hasAddress: false))
        XCTAssertFalse(StreetLookup.shouldRequest(start, last: start, elapsed: 180, hasAddress: true))
        XCTAssertFalse(StreetLookup.shouldRequest(moved, last: start, elapsed: 59, hasAddress: true))
        XCTAssertTrue(StreetLookup.shouldRequest(moved, last: start, elapsed: 60, hasAddress: true))
        XCTAssertTrue(StreetLookup.shouldRequest(start, last: start, elapsed: 60, hasAddress: false))
        XCTAssertFalse(StreetLookup.shouldRequest(point(52, accuracy: 600), last: nil,
                                                 elapsed: 60, hasAddress: false))
    }

    func testRowsAndSeparation() {
        XCTAssertEqual(LiveRenderer.rows("hey there", style: .double), ["HEY", "THERE"])
        XCTAssertEqual(LiveRenderer.rows("A|B", style: .double), ["A", "B"])
        XCTAssertEqual(LiveRenderer.rows("A|B", style: .large), ["A B"])
        XCTAssertEqual(LiveRenderer.rows("A|B|C", style: .double), ["A", "B C"])
        XCTAssertEqual(LiveRenderer.rows("ONE TWO THREE", style: .double), ["ONE TWO", "THREE"])
        XCTAssertEqual(LiveRenderer.rows("ABCDEFGHIJK", style: .double), ["ABCDEFGHIJK"])
        XCTAssertEqual(LiveRenderer.rows("ABCDEFGHIJKL", style: .double), ["ABCDEF", "GHIJKL"])
        let frame = LiveRenderer.frame("HI|RW", style: .double, time: 0)
        XCTAssertEqual(frame.count, 88)
        XCTAssertTrue((0..<44).contains { Pixels.lit(frame, $0, 0) })
        XCTAssertFalse((0..<44).contains { Pixels.lit(frame, $0, 5) })
        XCTAssertTrue((0..<44).contains { Pixels.lit(frame, $0, 10) })
    }

    func testClockAndScroll() {
        let clock = LiveRenderer.frame("12:34:56", style: .large, time: 0, clock: true)
        XCTAssertEqual(clock, LiveRenderer.frame("12:34:56", style: .large, time: 5, clock: true))
        XCTAssertNotEqual(clock, LiveRenderer.frame("12:34:57", style: .large, time: 0, clock: true))
        let long = "A MESSAGE THAT SCROLLS"
        XCTAssertNotEqual(LiveRenderer.frame(long, style: .small, time: 0),
                          LiveRenderer.frame(long, style: .small, time: 1))
    }

    func testStopwatch() {
        var clock = Stopwatch()
        clock.toggle(1)
        clock.toggle(10)
        XCTAssertEqual(clock.seconds(50), 9)
        clock.toggle(80)
        XCTAssertEqual(clock.seconds(82), 11)
        XCTAssertEqual(Stopwatch.label(61), "01:01")
        XCTAssertEqual(Stopwatch.label(-20), "00:00")
    }

    func testBackpressureAndPlayback() {
        let stream = BadgeStream()
        var writes: [Data] = []
        var done = false
        stream.write = { bytes in if let bytes { writes.append(bytes) } }
        stream.finished = { error in
            XCTAssertNil(error)
            done = true
        }
        stream.start()
        XCTAssertEqual(writes, [Data([2, 0])])
        stream.result(0)
        XCTAssertFalse(stream.active)
        stream.ack()
        XCTAssertTrue(stream.active)
        stream.offer(Pixels.blank)
        var latest = Pixels.blank
        Pixels.set(&latest, x: 43, y: 10, on: true)
        stream.offer(latest)
        Pixels.set(&latest, x: 0, y: 0, on: true)
        stream.offer(latest)
        XCTAssertEqual(writes.count, 2)
        stream.ack()
        XCTAssertEqual(writes.count, 2)
        stream.result(0)
        XCTAssertEqual(writes.last, Data([3]) + latest)
        stream.stop()
        stream.result(0)
        stream.ack()
        XCTAssertEqual(writes.last, Data([2, 1]))
        XCTAssertFalse(done)
        stream.ack()
        stream.result(0)
        XCTAssertTrue(done)
        XCTAssertFalse(stream.busy)
    }
}
