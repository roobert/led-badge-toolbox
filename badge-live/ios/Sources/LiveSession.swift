import Combine
import SwiftUI

/// The monotonic clock includes time spent asleep, even when iOS delays a callback.
enum LiveTime {
    private static let start = ContinuousClock.now
    static var now: TimeInterval {
        let elapsed = start.duration(to: .now).components
        return Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
    }
}

struct StreamOutput {
    let id: UUID
    let offer: (Data) -> Void
    let stop: () -> Void
}

/// Owns the badge connections and clock independently of the visible preview.
@MainActor
final class LiveSession: ObservableObject {
    let radio = Radio(.stream)
    let coordinates = Coordinates()
    private let nearby = Nearby()
    private let activity: StreamActivity?
    private var connections: AnyCancellable?
    private var observations = Set<AnyCancellable>()
    private var outputs = [StreamOutput]()
    private var foreground = false
    private var timer: Timer?
    private var lastTick: TimeInterval = -.infinity
    private var interval: TimeInterval { 1 / Double(max(1, rate)) }
    var running: Bool { timer != nil }

    @Published var source = Feed.clock
    @Published var fixed = [UUID: Feed]()
    @Published var style = LineStyle.double
    static let frameRates = [1, 4, 8, 12, 16, 20]
    @Published var rate = LiveSession.frameRates.max()! {
        didSet { if rate != oldValue { reschedule() } }
    }
    @Published var message = "HELLO|WORLD"
    @Published var includeUnnamed = true
    @Published var locationDisplay = LocationDisplay.split
    @Published var preview = Pixels.blank
    @Published var clockTime = ""
    @Published var stopwatch = Stopwatch()
    @Published var countdown = Stopwatch()
    @Published var duration = 300
    @Published private(set) var liveCount = 0
    @Published private(set) var reconnecting = Set<UUID>()

    var streamStatus: StreamAttributes.ContentState {
        .init(count: liveCount, reconnecting: reconnecting.count)
    }

    private var locationReconnecting: Bool {
        reconnecting.contains { (fixed[$0] ?? source) == .location }
    }

    private static let clock: DateFormatter = formatter("HH:mm:ss")
    private static let day: DateFormatter = formatter("EEE dd MMM")
    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    init(activity: StreamActivity? = nil) {
        self.activity = activity
        connections = radio.$badges.sink { [weak self] links in
            self?.observe(links)
        }
        coordinates.onUpdate = { [weak self] in self?.handleWake() }
        nearby.onUpdate = { [weak self] in self?.handleWake() }
    }

    private func observe(_ links: [BadgeLink]) {
        observations.removeAll()
        for link in links {
            // Defer reading @Published values until the delegate has completed its mutation.
            link.$phase.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.syncOutputs() }
                .store(in: &observations)
            link.$completed.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.handleWake() }
                .store(in: &observations)
        }
        syncOutputs(links)
    }

    private func syncOutputs(_ links: [BadgeLink]? = nil) {
        let links = links ?? radio.badges
        let active = links.filter { $0.phase == .live }
        let pending = Set(links.filter(\.reconnecting).map(\.id))
        guard active.map(\.id) != outputs.map(\.id) || pending != reconnecting else { return }
        setOutputs(active.map { link in
            StreamOutput(id: link.id, offer: link.offer, stop: link.stop)
        }, reconnecting: pending)
    }

    func setOutputs(_ streams: [StreamOutput], reconnecting pending: Set<UUID> = []) {
        outputs = streams
        liveCount = streams.count
        reconnecting = pending
        activity?.sync(streamStatus, foreground: foreground)
        reschedule()
    }

    func setPhase(_ phase: ScenePhase) {
        // Keep sending through system overlays, including Bluetooth pairing prompts.
        if phase == .inactive { return }
        foreground = phase == .active
        if !foreground && radio.scanning { radio.stopScan() }
        activity?.sync(streamStatus, foreground: foreground)
        reschedule()
    }

    func stopAll() {
        radio.stopScan()
        let current = Set(outputs.map(\.id))
        for link in radio.badges where !current.contains(link.id) { link.stop() }
        for output in outputs { output.stop() }
        setOutputs([])
    }

    private func reschedule() {
        timer?.invalidate()
        timer = nil
        guard foreground || !outputs.isEmpty else {
            coordinates.setActive(false, reconnecting: locationReconnecting)
            nearby.setActive(false)
            return
        }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                self.tick()
            }
        }
        timer.fireDate = Date(timeIntervalSinceNow: interval)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    /// When a Bluetooth reply or location update wakes a suspended app, send the
    /// current frame. Never replay a backlog from before the suspension.
    func handleWake(time: TimeInterval = LiveTime.now, date: Date = Date()) {
        guard !foreground, !outputs.isEmpty, time - lastTick >= interval else { return }
        tick(time: time, date: date)
        timer?.fireDate = Date(timeIntervalSinceNow: interval)
    }

    func tick(time: TimeInterval = LiveTime.now, date: Date = Date()) {
        guard foreground || !outputs.isEmpty else { return }
        lastTick = time
        if foreground && source == .clock {
            let value = Self.clock.string(from: date)
            if value != clockTime { clockTime = value }
        }
        if countdown.started != nil && countdown.seconds(time) >= Double(duration) {
            countdown = Stopwatch(started: nil, previous: Double(duration))
        }

        let streaming = Set(outputs.map { fixed[$0.id] ?? source })
        var feeds = streaming
        if foreground { feeds.insert(source) }
        coordinates.setActive(feeds.contains(.location), display: locationDisplay,
                              streaming: streaming.contains(.location), foreground: foreground,
                              reconnecting: locationReconnecting)
        nearby.setActive(feeds.contains(.nearby))

        var frames = [Feed: Data]()
        for feed in feeds {
            frames[feed] = frame(feed, time: time, date: date)
        }
        if foreground, let image = frames[source], image != preview { preview = image }
        for output in outputs {
            if let image = frames[fixed[output.id] ?? source] { output.offer(image) }
        }
    }

    private func frame(_ feed: Feed, time: TimeInterval, date: Date) -> Data {
        let two = style == .double
        let value: String
        switch feed {
        case .cycle: return frame(Int(time / 5).isMultiple(of: 2) ? .clock : .message, time: time, date: date)
        case .clock:
            value = Self.clock.string(from: date) + (two ? "|" + Self.day.string(from: date) : "")
        case .message: value = message
        case .stopwatch: value = (two ? "STOPWATCH|" : "") + Stopwatch.label(stopwatch.seconds(time))
        case .countdown:
            let seconds = ceil(Double(duration) - countdown.seconds(time))
            value = (two ? "COUNTDOWN|" : "") + Stopwatch.label(seconds)
        case .location: return coordinates.frame(time: time)
        case .nearby: value = nearby.value(time: time, includeUnnamed: includeUnnamed, two: two)
        }
        return LiveRenderer.frame(value, style: style, time: time, clock: feed == .clock)
    }
}
