import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct SceneItem: Decodable, Identifiable {
    let id: Int
    let name: String
    let sample: Int
    let description: String
    let a: [String]
    let b: [String]
    let lines: [[String]]?

    static let library: [SceneItem] = {
        guard let url = Bundle.main.url(forResource: "Gallery", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SceneItem].self, from: data)) ?? []
    }()
}

/// Scene calls share a C framebuffer. Generate complete, immutable snapshots on the main queue.
enum SceneFactory {
    static func make(scene: Int, lines: [String] = [], mode: Int = 0, a: Int = 0, b: Int = 0) -> [[Data]] {
        reset(Int32(scene))
        layout(0, Int32(mode))
        let chars = message()!
        let battery = scene == Int(BATTERY)
        // Battery stores three pairs of short lines in the shared two-line buffer.
        let stride = battery ? 10 : Int(MESSAGE_SIZE)
        let limit: Int
        switch scene {
        case Int(CAT): limit = 4
        case Int(DISSOLVE): limit = 7
        default: limit = stride - 1
        }
        memset(chars, 0, 2 * Int(MESSAGE_SIZE))
        for (index, line) in lines.prefix(battery ? 6 : 2).enumerated() {
            let start = index * stride
            for (offset, byte) in Pixels.ascii(line, limit: limit).utf8.enumerated() {
                chars[start + offset] = Int8(byte)
            }
        }
        for _ in 0..<a { press(Int32(KEY_A), 0) }
        for _ in 0..<b { press(Int32(KEY_B), 0) }
        let count = max(1, min(Int(MAX_FRAMES), Int(period())))
        var loops: [[Data]] = []
        for slot in 0..<(battery ? 3 : 1) {
            if slot != 0 { press(Int32(KEY_A), 0) }
            loops.append((0..<count).map { Data(bytes: render(UInt32($0)), count: Pixels.frameBytes) })
        }
        return loops
    }

    static func gallery(_ item: SceneItem, a: Int = 0, b: Int = 0, word: String = "40C3") -> [[Data]] {
        make(scene: item.id, lines: item.lines?.flatMap { $0 } ?? [word], a: a, b: b)
    }
}

struct SampledImage {
    let samples: [Data]
    let portrait: Bool

    init(url: URL) throws {
        var turned: Int32 = 0
        guard let data = BMImageSamples(url, &turned), !data.isEmpty,
              data.allSatisfy({ $0.count == Pixels.count * MemoryLayout<Int16>.stride }) else { throw ArtError.image }
        samples = data
        portrait = turned != 0
    }

    func frames(threshold: Int, invert: Bool) -> [[Data]] {
        let width = portrait ? Pixels.height : Pixels.width
        let turn = Int32(portrait ? LEFT : HORIZONTAL)
        return [samples.map { sample in
            var frame = Pixels.blank
            sample.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                for index in 0..<Pixels.count {
                    let offset = index * MemoryLayout<Int16>.stride
                    let light = Int(bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self))
                    guard light >= 0, (light >= threshold) != invert else { continue }
                    let pixel = Int(BadgeIndex(Int32(index % width), Int32(index / width), turn))
                    Pixels.set(&frame, x: pixel % Pixels.width, y: pixel / Pixels.width, on: true)
                }
            }
            return frame
        }]
    }
}

enum ArtError: LocalizedError {
    case image, file, export
    var errorDescription: String? {
        switch self {
        case .image: "Choose an image or GIF of up to 16 MB."
        case .file: "Choose a valid Badge Studio .badge file."
        case .export: "Cannot encode this artwork. Check the frame count."
        }
    }
}

struct ArtDocument: FileDocument {
    static let badgeType = UTType(filenameExtension: "badge") ?? .data
    static var readableContentTypes: [UTType] { [badgeType, .gif, .png] }
    let type: UTType
    let data: Data

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw ArtError.file }
        type = configuration.contentType
        data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    init(playlist: [[Data]]) throws {
        guard let bytes = BadgeFile(playlist) else { throw ArtError.export }
        data = bytes
        type = Self.badgeType
    }

    static func decode(_ data: Data) throws -> [[Data]] {
        var slots: Int32 = 0
        guard let value = BMColumns(data, &slots) else { throw ArtError.file }
        let hex = Array(value.utf8)
        let count = hex.count / (3 * Pixels.width * Int(slots))
        var offset = 0
        var playlist = [[Data]]()
        for _ in 0..<slots {
            var frames = [Data]()
            for _ in 0..<count {
                var frame = Data(capacity: Pixels.frameBytes)
                for _ in 0..<Pixels.width {
                    let chars = String(decoding: hex[offset..<(offset + 3)], as: UTF8.self)
                    guard let bits = UInt16(chars, radix: 16) else { throw ArtError.file }
                    frame.append(UInt8(truncatingIfNeeded: bits))
                    frame.append(UInt8(bits >> 8))
                    offset += 3
                }
                frames.append(frame)
            }
            playlist.append(frames)
        }
        return playlist
    }

    init(images: [Data], gif: Bool) throws {
        type = gif ? .gif : .png
        let result = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(result, type.identifier as CFString,
                                                            images.count, nil) else { throw ArtError.export }
        if gif {
            let options = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
            CGImageDestinationSetProperties(writer, options as CFDictionary)
        }
        let fps = Animation.framesPerSecond
        for (index, frame) in images.enumerated() {
            let bytes = Data((0..<Pixels.count).map {
                Pixels.lit(frame, $0 % Pixels.width, $0 / Pixels.width) ? UInt8(255) : 0
            })
            guard let provider = CGDataProvider(data: bytes as CFData),
                  let image = CGImage(width: Pixels.width, height: Pixels.height, bitsPerComponent: 8, bitsPerPixel: 8,
                                      bytesPerRow: Pixels.width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            else { throw ArtError.export }
            // GIF counts hundredths of a second. Alternate 12 and 13 to average 8 fps.
            let ticks = (index + 1) * 100 / fps - index * 100 / fps
            let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: Double(ticks) / 100]]
            CGImageDestinationAddImage(writer, image, gif ? delay as CFDictionary : nil)
        }
        guard CGImageDestinationFinalize(writer) else { throw ArtError.export }
        data = result as Data
    }
}
