import SwiftUI

struct Animation {
    // B1144C mode 0x75 uses five 25 ms steps per frame.
    static let framesPerSecond = 8

    var loops: [[Data]]
    var slot = 0
    var index = 0
    var count: Int { loops[slot].count }
    var frame: Data {
        get { loops[slot][index] }
        set { loops[slot][index] = newValue }
    }
    var canAddFrame: Bool { loops.count == 1 && count < Int(MAX_FRAMES) }
    var transferCount: Int {
        let n = loops[0].count
        let sent = n == 1 ? 1 : min(28, n + n % 2)
        return loops.count * sent
    }
}

final class Editor: ObservableObject {
    enum Tool { case gallery, marquee, draw, image }
    @Published private(set) var art = Animation(loops: [[Pixels.blank]])
    @Published private(set) var tool = Tool.draw
    @Published var playing = false
    @Published private(set) var selected: SceneItem?
    @Published var lines = ["HELLO", "WORLD"]
    @Published var mode = 2
    @Published var word = "40C3"
    @Published var threshold = 96.0
    @Published var invert = false
    @Published private(set) var a = 0
    @Published private(set) var b = 0
    @Published private(set) var canUndo = false

    private var imported: SampledImage?
    private var history: [Animation] = []

    init() {
        let scenes = SceneItem.library
        if let initial = scenes.first(where: { $0.id == Int(DISSOLVE) }) ?? scenes.first {
            open(initial)
        }
    }

    private func remember() {
        if history.count == 40 { history.removeFirst() }
        history.append(art)
        canUndo = true
    }

    func undo() {
        guard let previous = history.popLast() else { return }
        playing = false
        tool = .draw
        art = previous
        canUndo = !history.isEmpty
    }

    func open(_ item: SceneItem) {
        remember()
        selected = item
        a = 0
        b = 0
        word = "40C3"
        tool = .gallery
        regenerate()
        playing = true
    }

    func marquee() {
        remember()
        tool = .marquee
        regenerate()
        playing = true
    }

    func blank() {
        remember()
        art = Animation(loops: [[Pixels.blank]])
        edit()
    }

    func edit() {
        playing = false
        tool = .draw
    }

    func load(_ url: URL) throws {
        let scope = url.startAccessingSecurityScopedResource()
        defer { if scope { url.stopAccessingSecurityScopedResource() } }
        if url.pathExtension.lowercased() == "badge" {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
            guard size <= 3800 else { throw ArtError.file }
            let loops = try ArtDocument.decode(Data(contentsOf: url))
            remember()
            art = Animation(loops: loops)
            tool = .draw
        } else {
            let image = try SampledImage(url: url)
            remember()
            imported = image
            threshold = 96
            invert = false
            tool = .image
            regenerate()
        }
        playing = art.count > 1
    }

    func regenerate() {
        let loops: [[Data]]
        switch tool {
        case .draw: return
        case .image:
            guard let imported else { return }
            loops = imported.frames(threshold: Int(threshold), invert: invert)
        case .gallery:
            guard let selected else { return }
            loops = SceneFactory.gallery(selected, a: a, b: b, word: word)
        case .marquee:
            loops = SceneFactory.make(scene: Int(MARQUEE), lines: lines, mode: mode)
        }
        art = Animation(loops: loops, slot: min(art.slot, loops.count - 1))
    }

    func toggle(_ key: Int) {
        guard let selected else { return }
        if key == Int(KEY_A) {
            let states: Int
            switch selected.id {
            case Int(CAT): states = 1000
            case Int(GRAVITY): states = 4
            default: states = 2
            }
            a = (a + 1) % states
        } else {
            let states = [Int(SPACE), Int(RAIN)].contains(selected.id) ? 3 : 2
            b = (b + 1) % states
        }
        regenerate()
    }

    func select(slot: Int) {
        guard art.loops.indices.contains(slot) else { return }
        art.slot = slot
        art.index = 0
    }

    func select(frame: Int) {
        playing = false
        art.index = min(art.count - 1, max(0, frame))
    }

    func step(_ delta: Int = 1) {
        art.index = (art.index + delta + art.count) % art.count
    }

    func paint(x: Int, y: Int, on: Bool, first: Bool) {
        guard tool == .draw, !playing else { return }
        if first { remember() }
        Pixels.set(&art.frame, x: x, y: y, on: on)
    }

    func add(copy: Bool) {
        guard art.canAddFrame else { return }
        remember()
        let next = art.index + 1
        let image = copy ? art.frame : Pixels.blank
        art.loops[0].insert(image, at: next)
        select(frame: next)
    }

    func remove() {
        guard art.loops.count == 1, art.count > 1 else { return }
        remember()
        let current = art.index
        art.loops[0].remove(at: current)
        select(frame: current)
    }

    func clear() {
        remember()
        playing = false
        art.frame = Pixels.blank
    }
}
