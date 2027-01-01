import CoreBluetooth
import SwiftUI
import XCTest
@testable import BadgeLive

final class StreamingTests: XCTestCase {
    @MainActor
    func testLiveDefaultsAndManualChoices() {
        let session = LiveSession()
        XCTAssertEqual(session.rate, LiveSession.frameRates.max())
        XCTAssertEqual(session.rate, 20)
        XCTAssertEqual(session.locationDisplay, .split)
        session.rate = 4
        session.locationDisplay = .coordinates
        session.source = .location
        XCTAssertEqual(session.rate, 4)
        XCTAssertEqual(session.locationDisplay, .coordinates)
    }

    func testStreamRecoveryStartsOnlyAfterEntryAndStopsExplicitly() {
        var recovery = StreamRecovery()
        let timeout = NSError(domain: CBErrorDomain, code: CBError.connectionTimeout.rawValue)
        XCTAssertFalse(recovery.canRetry(timeout))
        recovery.started()
        XCTAssertTrue(recovery.canRetry(timeout))
        XCTAssertTrue(recovery.canRetry(nil))
        XCTAssertTrue(recovery.canRetry(NSError(domain: CBErrorDomain, code: CBError.peripheralDisconnected.rawValue)))
        XCTAssertFalse(recovery.canRetry(NSError(domain: CBErrorDomain, code: CBError.peerRemovedPairingInformation.rawValue)))
        XCTAssertFalse(recovery.canRetry(NSError(domain: CBATTErrorDomain, code: 5)))
        recovery.stop()
        XCTAssertFalse(recovery.canRetry(timeout))
        XCTAssertFalse(recovery.canRetry(nil))
    }

    func testFailedReconnectBacksOffIndependentlyAndResetsOnSuccess() {
        var first = StreamRecovery(), second = StreamRecovery()
        first.started()
        second.started()
        XCTAssertEqual((0..<9).map { _ in first.nextDelay() }, [0, 1, 2, 4, 8, 16, 30, 30, 30])
        XCTAssertEqual(second.nextDelay(), 0)
        first.started()
        XCTAssertEqual(first.nextDelay(), 0)
    }

    @MainActor
    func testReconnectionPreservesPinnedSourceAndOtherStreams() {
        let session = LiveSession()
        let a = UUID(), b = UUID()
        session.source = .clock
        session.fixed[b] = .message
        session.message = "BEFORE"
        var sent = [Data]()
        let first = StreamOutput(id: a, offer: { _ in }, stop: {})
        let second = StreamOutput(id: b, offer: { sent.append($0) }, stop: {})
        session.setPhase(.active)
        session.setOutputs([first, second])
        session.setOutputs([first], reconnecting: [b])
        XCTAssertEqual(session.liveCount, 1)
        XCTAssertEqual(session.streamStatus.summary, "1 live · 1 reconnecting")
        session.setPhase(.background)
        session.setOutputs([], reconnecting: [b])
        XCTAssertFalse(session.running)
        XCTAssertEqual(session.streamStatus.summary, "Reconnecting…")
        session.message = "AFTER"
        let before = sent.count
        session.setOutputs([second])
        XCTAssertEqual(sent.count, before + 1)
        XCTAssertEqual(sent.last, LiveRenderer.frame("AFTER", style: .double, time: 0))
        XCTAssertTrue(session.running)
        session.setOutputs([], reconnecting: [b])
        session.stopAll()
        XCTAssertEqual(session.streamStatus.total, 0)
        XCTAssertFalse(session.running)
    }

    func testInstalledBackgroundModes() {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        XCTAssertEqual(Set(modes ?? []), ["bluetooth-central", "location"])
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool, true)
        let widget = Bundle.main.builtInPlugInsURL?.appendingPathComponent("BadgeLiveStatus.appex")
        XCTAssertNotNil(widget.flatMap { Bundle(url: $0) })
    }

    @MainActor
    func testAppSwitchPreservesPinnedAndFollowingStreams() {
        let session = LiveSession()
        session.setPhase(.active)
        let a = UUID(), b = UUID()
        session.source = .clock
        session.fixed[b] = .message
        session.message = "HI|THERE"
        var clockFrames: [Data] = [], textFrames: [Data] = []
        var stopped = 0
        session.setOutputs([
            StreamOutput(id: a, offer: { clockFrames.append($0) }, stop: { stopped += 1 }),
            StreamOutput(id: b, offer: { textFrames.append($0) }, stop: { stopped += 1 })
        ])
        let preview = session.preview
        session.setPhase(.inactive)
        session.setPhase(.background)
        XCTAssertTrue(session.running)
        XCTAssertEqual(session.liveCount, 2)
        XCTAssertEqual(stopped, 0)
        let date = Date(timeIntervalSinceReferenceDate: 1_000)
        session.tick(time: 1, date: date)
        let first = clockFrames.last
        let before = clockFrames.count
        session.tick(time: 22, date: date.addingTimeInterval(21))
        XCTAssertEqual(clockFrames.count, before + 1)
        XCTAssertNotEqual(first, clockFrames.last)
        XCTAssertEqual(session.preview, preview)
        XCTAssertEqual(textFrames.last, LiveRenderer.frame("HI|THERE", style: .double, time: 22))
        session.stopAll()
        XCTAssertEqual(stopped, 2)
        XCTAssertFalse(session.running)
        let sent = clockFrames.count
        session.tick()
        XCTAssertEqual(clockFrames.count, sent)
    }

    @MainActor
    func testDelayedWakeSendsCurrentFrameOnceAndRespectsStop() {
        let session = LiveSession()
        session.rate = 1
        session.source = .stopwatch
        session.stopwatch.toggle(1)
        var frames: [Data] = []
        session.setPhase(.background)
        session.setOutputs([StreamOutput(id: UUID(), offer: { frames.append($0) }, stop: {})])
        session.tick(time: 1)
        frames.removeAll()
        session.handleWake(time: 46)
        session.handleWake(time: 46.05)
        XCTAssertEqual(frames, [LiveRenderer.frame("STOPWATCH|00:45", style: .double, time: 46)])
        session.stopAll()
        session.handleWake(time: 80)
        XCTAssertEqual(frames.count, 1)
    }

    @MainActor
    func testBackgroundTimerAndDisconnect() async throws {
        let session = LiveSession()
        session.source = .message
        session.message = "SCROLLING TEXT THAT MOVES"
        session.style = .small
        session.setPhase(.active)
        session.setPhase(.background)
        XCTAssertFalse(session.running)
        var frames: [Data] = []
        session.setOutputs([StreamOutput(id: UUID(), offer: { frames.append($0) },
                                         stop: { XCTFail("Disconnect cannot send a stop command") })])
        XCTAssertTrue(session.running)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertGreaterThan(Set(frames).count, 1)
        session.setOutputs([])
        XCTAssertFalse(session.running)
        session.setPhase(.active)
        XCTAssertTrue(session.running)
        session.setPhase(.background)
        XCTAssertFalse(session.running)
    }

    @MainActor
    func testPlaybackCommandOnlyOnExplicitStop() {
        let session = LiveSession()
        let stream = BadgeStream()
        var packets = [Data]()
        stream.write = { if let bytes = $0 { packets.append(bytes) } }
        stream.finished = { XCTAssertNil($0) }
        stream.start()
        stream.ack()
        stream.result(0)
        session.setPhase(.active)
        session.setOutputs([StreamOutput(id: UUID(), offer: { stream.offer($0) },
                                         stop: { stream.stop() })])
        session.setPhase(.background)
        session.setPhase(.active)
        session.setPhase(.background)
        XCTAssertEqual(packets.map(\.count), [2, 89])
        XCTAssertEqual(packets.first, Data([2, 0]))
        session.stopAll()
        XCTAssertEqual(packets.count, 2)
        stream.result(0)
        stream.ack()
        XCTAssertEqual(packets.last, Data([2, 1]))
        stream.ack()
        stream.result(0)
        XCTAssertFalse(stream.busy)
    }
}
