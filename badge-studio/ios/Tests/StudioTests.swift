import UIKit
import XCTest
@testable import BadgeStudio

final class StudioTests: XCTestCase {
    func testBadgeBatterySymbols() throws {
        for value in [0, 20, 50, 75, 100] {
            let reading = try XCTUnwrap(BadgeBattery(Data([UInt8(value)])))
            XCTAssertNotNil(UIImage(systemName: reading.symbol))
        }
        XCTAssertEqual(BadgeBattery(Data([0]))?.symbol, "battery.0percent")
        XCTAssertEqual(BadgeBattery(Data([100]))?.symbol, "battery.100percent")
    }

    func testInitialPlayback() throws {
        let editor = Editor()
        XCTAssertEqual(editor.selected?.name, "Dissolve")
        XCTAssertEqual(editor.word, "40C3")
        XCTAssertTrue(editor.playing)
        XCTAssertEqual(Animation.framesPerSecond, 8)
        let bytes = try XCTUnwrap(BluetoothBytes(editor.art.loops))
        XCTAssertEqual(bytes[8], 0x75)
    }

    func testScenes() throws {
        XCTAssertEqual(SceneItem.library.count, 15)
        for item in SceneItem.library {
            let loops = SceneFactory.gallery(item)
            XCTAssertEqual(loops.count, item.id == 15 ? 3 : 1)
            let art = Animation(loops: loops)
            let bytes = try ArtDocument(playlist: loops).data
            let decoded = try ArtDocument.decode(bytes)
            XCTAssertEqual(decoded.flatMap { $0 }.count, art.transferCount)
            XCTAssertEqual(decoded.first?.first, loops.first?.first)
            XCTAssertEqual(decoded.last?.last, loops.last?.last)
            let payload = try XCTUnwrap(BluetoothBytes(loops))
            XCTAssertEqual(payload.prefix(4), Data("wang".utf8))
            XCTAssertTrue(payload.count.isMultiple(of: 16))
            XCTAssertEqual(payload, BluetoothBytes(decoded))
        }
    }

    func testArtworkValidationAndBits() throws {
        var frame = Pixels.blank
        Pixels.set(&frame, x: 0, y: 0, on: true)
        Pixels.set(&frame, x: 43, y: 10, on: true)
        XCTAssertEqual(frame.first, 1)
        XCTAssertEqual(frame.last, 4)
        let bytes = try ArtDocument(playlist: [[frame]]).data
        XCTAssertEqual(try ArtDocument.decode(bytes), [[frame]])
        XCTAssertThrowsError(try ArtDocument.decode(Data("{}".utf8)))
        XCTAssertThrowsError(try ArtDocument.decode(Data(repeating: 0, count: 3801)))
        frame[1] = 8
        XCTAssertThrowsError(try ArtDocument(playlist: [[frame]]))
    }

    func testFrameEditsAndUndo() throws {
        let editor = Editor()
        let scene = try XCTUnwrap(SceneItem.library.first)
        editor.open(scene)
        let original = editor.art
        editor.select(frame: 1)
        editor.edit()
        let on = Pixels.lit(editor.art.frame, 5, 5)
        editor.paint(x: 5, y: 5, on: !on, first: true)
        XCTAssertNotEqual(editor.art.frame, original.loops[0][1])
        XCTAssertEqual(editor.art.loops[0][0], original.loops[0][0])
        editor.undo()
        XCTAssertEqual(editor.art.loops, original.loops)
        editor.blank()
        editor.paint(x: 0, y: 0, on: true, first: true)
        editor.add(copy: true)
        XCTAssertEqual(editor.art.count, 2)
        editor.clear()
        XCTAssertNotEqual(editor.art.loops[0][0], editor.art.frame)
        editor.remove()
        XCTAssertEqual(editor.art.count, 1)
        for _ in 0..<50 { editor.add(copy: false) }
        XCTAssertEqual(editor.art.count, 42)
        XCTAssertEqual(editor.art.transferCount, 28)
    }

    func testMediaRoundTrip() throws {
        let frames = SceneFactory.make(scene: 1, lines: ["HELLO", "WORLD"], mode: 2)[0]
        for gif in [false, true] {
            let chosen = gif ? Array(frames.prefix(4)) : [frames[0]]
            let file = try ArtDocument(images: chosen, gif: gif)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            try file.data.write(to: url)
            let samples = try SampledImage(url: url)
            XCTAssertEqual(samples.frames(threshold: 96, invert: false)[0], chosen)
        }
    }
}
