import SwiftUI

enum Pixels {
    static let width = Int(WIDTH)
    static let height = Int(HEIGHT)
    static let count = width * height
    static let frameBytes = width * MemoryLayout<Column>.size
    static let blank = Data(repeating: 0, count: frameBytes)

    static func lit(_ frame: Data, _ x: Int, _ y: Int) -> Bool {
        let byte = frame[frame.startIndex + x * 2 + y / 8]
        return byte & (1 << (y % 8)) != 0
    }

    static func set(_ frame: inout Data, x: Int, y: Int, on: Bool) {
        let index = frame.startIndex + x * 2 + y / 8
        let mask: UInt8 = 1 << (y % 8)
        if on { frame[index] |= mask } else { frame[index] &= ~mask }
    }

    static func ascii(_ input: String, limit: Int = 96) -> String {
        let chars = input.folding(options: [.diacriticInsensitive], locale: .current).uppercased()
        return String(chars.prefix(limit).map { letter -> Character in
            if let value = letter.asciiValue, (32...95).contains(value) { return letter }
            return "?"
        })
    }
}

/// The drawing area has exactly the same bounds as the LED cells.
struct Matrix: View {
    let frame: Data
    var tint: Color
    var edit: ((Int, Int, Bool, Bool) -> Void)? = nil
    var firstColumn = 0
    var columns = Pixels.width
    @State private var last: (x: Int, y: Int)?
    @State private var ink = true

    var body: some View {
        GeometryReader { proxy in
            let pitch = proxy.size.width / CGFloat(max(1, columns))
            let valid = frame.count == Pixels.frameBytes && firstColumn >= 0 &&
                columns > 0 && columns <= Pixels.width && firstColumn <= Pixels.width - columns
            Canvas { context, _ in
                guard valid else { return }
                var on = Path()
                var off = Path()
                for y in 0..<Pixels.height {
                    for x in 0..<columns {
                        let rect = CGRect(x: CGFloat(x) * pitch, y: CGFloat(y) * pitch,
                                          width: pitch, height: pitch).insetBy(dx: pitch * 0.105, dy: pitch * 0.105)
                        if Pixels.lit(frame, firstColumn + x, y) { on.addEllipse(in: rect) }
                        else { off.addEllipse(in: rect) }
                    }
                }
                context.fill(off, with: .color(Color(white: 0.16)))
                context.fill(on, with: .color(tint))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                guard valid, let edit, pitch > 0 else { return }
                let x = min(columns - 1, max(0, Int(event.location.x / pitch)))
                let y = min(Pixels.height - 1, max(0, Int(event.location.y / pitch)))
                if let last {
                    let dx = x - last.x, dy = y - last.y
                    let steps = max(abs(dx), abs(dy))
                    guard steps > 0 else { return }
                    for step in 1...steps {
                        edit(firstColumn + last.x + dx * step / steps, last.y + dy * step / steps, ink, false)
                    }
                } else {
                    ink = !Pixels.lit(frame, firstColumn + x, y)
                    edit(firstColumn + x, y, ink, true)
                }
                last = (x, y)
            }.onEnded { _ in last = nil }, including: edit == nil ? .none : .all)
        }
        .aspectRatio(CGFloat(max(1, columns)) / CGFloat(Pixels.height), contentMode: .fit)
        .padding(12)
        .background(Color(white: 0.045), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(edit == nil ? "44 by 11 badge preview" : "Pixel editor. Drag to draw or erase.")
    }
}

struct ScanControl: View {
    @ObservedObject var radio: Radio

    var body: some View {
        HStack {
            Label("Badges", systemImage: "antenna.radiowaves.left.and.right")
                .font(.headline)
            Spacer()
            if radio.scanning { ProgressView().controlSize(.small) }
            Button(radio.scanning ? "Stop scan" : "Scan") {
                if radio.scanning { radio.stopScan() } else { radio.scan() }
            }
            .buttonStyle(.bordered)
        }
        Text(radio.notice).font(.footnote).foregroundStyle(.secondary)
    }
}

struct BadgeBatteryLabel: View {
    let battery: BadgeBattery
    var last = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: battery.symbol)
                .foregroundStyle(battery.percent <= 20 ? Color.red : Color.secondary)
            Text(last ? "Last \(battery.percent)%" : "\(battery.percent)%")
                .monospacedDigit()
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(last ? "Last battery reading" : "Badge battery")
        .accessibilityValue("\(battery.percent) percent")
    }
}

struct BadgeRow<Controls: View>: View {
    @ObservedObject var link: BadgeLink
    @ViewBuilder let controls: () -> Controls
    @Environment(\.scenePhase) private var scenePhase

    private var refreshBattery: Bool {
        scenePhase == .active && (link.phase == .ready || link.phase == .live)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(link.name).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if link.phase == .idle {
                    Button(link.task == .stream ? "Go live" : "Connect") { link.connect() }
                        .buttonStyle(.borderedProminent)
                } else if link.reconnecting {
                    Button("Stop") { link.stop() }.buttonStyle(.bordered)
                } else if link.phase == .checkingBattery {
                    Button("Cancel") { link.stop() }.buttonStyle(.bordered)
                } else {
                    Button(link.phase == .live ? "Stop" : "Disconnect") { link.stop() }
                        .buttonStyle(.bordered)
                        .disabled([.closing, .stopping, .sending].contains(link.phase))
                }
            }
            if link.phase == .sending {
                ProgressView(value: Double(link.completed), total: Double(link.total))
            }
            HStack {
                Text(link.status)
                    .foregroundStyle(link.phase == .live || link.phase == .ready ? Color.accentColor : .secondary)
                Spacer(minLength: 4)
                if link.phase == .idle {
                    Button {
                        link.connect(batteryOnly: true)
                    } label: {
                        if let battery = link.battery, battery.isRecent() {
                            HStack(spacing: 6) {
                                BadgeBatteryLabel(battery: battery, last: true)
                                Image(systemName: "arrow.clockwise").imageScale(.small)
                            }
                        } else {
                            Text("Check battery")
                        }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint("Connect briefly to read the battery level.")
                } else if [.ready, .live, .sending].contains(link.phase) {
                    if let battery = link.battery {
                        BadgeBatteryLabel(battery: battery)
                    } else {
                        Text("Battery —").foregroundStyle(.secondary)
                    }
                }
            }
            .font(.subheadline)
            controls()
        }
        .padding(.vertical, 4)
        .task(id: refreshBattery) {
            guard refreshBattery else { return }
            while !Task.isCancelled {
                link.refreshBattery()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private var detail: String {
        let shortID = String(link.id.uuidString.prefix(6))
        return [shortID, link.signal.map { "\($0) dBm" } ?? "", link.security]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
