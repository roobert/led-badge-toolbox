import SwiftUI

struct LiveView: View {
    @ObservedObject var session: LiveSession
    @ObservedObject var radio: Radio
    @ObservedObject var coordinates: Coordinates
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(session.source.rawValue, systemImage: session.source.symbol).font(.headline)
                            Spacer()
                            HStack(spacing: 5) {
                                Circle().frame(width: 7, height: 7)
                                Text(session.streamStatus.summary)
                            }
                                .font(.caption.bold())
                                .foregroundStyle(session.streamStatus.total == 0 ? Color.secondary : .accentColor)
                        }
                        .padding(.horizontal, 12)
                        Matrix(frame: session.preview, tint: .mint)
                            .accessibilityIdentifier("livePreview")
                            .accessibilityValue(session.source == .clock ? session.clockTime : session.source.rawValue)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 4, trailing: 0))
                }
                Section {
                    Picker("Source", selection: $session.source) {
                        ForEach(Feed.allCases) { feed in
                            Label(feed.rawValue, systemImage: feed.symbol).tag(feed)
                        }
                    }
                    sourceSettings
                    if session.source != .location {
                        Picker("Layout", selection: $session.style) {
                            ForEach(LineStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    Picker("Frame rate", selection: $session.rate) {
                        ForEach(LiveSession.frameRates, id: \.self) { Text("\($0) fps").tag($0) }
                    }
                }
                Section {
                    ScanControl(radio: radio)
                    ForEach(radio.badges) { link in
                        BadgeRow(link: link) {
                            Picker("Display", selection: Binding<Feed?>(
                                get: { session.fixed[link.id] },
                                set: { session.fixed[link.id] = $0 }
                            )) {
                                Text("Follow preview").tag(nil as Feed?)
                                ForEach(Feed.allCases) { feed in Text(feed.rawValue).tag(Optional(feed)) }
                            }
                        }
                    }
                    if session.streamStatus.total > 0 {
                        Button("Stop all streams", role: .destructive) { session.stopAll() }
                    }
                } footer: {
                    Text("You can switch apps or lock the screen. iOS may slow or pause updates. Tap Stop to restore the saved animation.")
                }
            }
            .navigationTitle("Badge Live")
            .scrollDismissesKeyboard(.interactively)
        }
        .tint(scheme == .dark ? .mint : Color(red: 0, green: 0.43, blue: 0.37))
    }

    @ViewBuilder private var sourceSettings: some View {
        switch session.source {
        case .message, .cycle:
            TextField("Live text", text: $session.message, axis: .vertical)
                .textInputAutocapitalization(.characters)
                .onChange(of: session.message) { _, new in session.message = String(new.prefix(96)) }
            Text(session.source == .cycle ? "Alternates between clock and text every five seconds." :
                    "Use | for a line break. Long messages scroll automatically.")
                .font(.footnote).foregroundStyle(.secondary)
        case .countdown:
            Stepper("Duration  \(Stopwatch.label(Double(session.duration)))", value: $session.duration, in: 30...5940, step: 30)
                .monospacedDigit().disabled(session.countdown.started != nil)
                .onChange(of: session.duration) { session.countdown = Stopwatch() }
            controls($session.countdown)
        case .stopwatch:
            controls($session.stopwatch)
        case .nearby:
            Toggle("Include unnamed devices", isOn: $session.includeUnnamed)
            Text("Unnamed devices show their short iOS ID. Nearby results may refresh less often in the background.")
                .font(.footnote).foregroundStyle(.secondary)
        case .location:
            Picker("Location display", selection: $session.locationDisplay) {
                ForEach(LocationDisplay.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 6) {
                Text(session.locationDisplay.caption)
                Text("A badge showing your location keeps updating in the background until you stop streaming.")
                if session.locationDisplay != .coordinates {
                    Text(coordinates.status).fontWeight(.medium)
                    Text("Uses Apple Maps. Anyone looking at the badge can see your address.")
                }
            }
            .font(.footnote).foregroundStyle(.secondary)
        case .clock:
            EmptyView()
        }
    }

    private func controls(_ timer: Binding<Stopwatch>) -> some View {
        HStack {
            Button(timer.wrappedValue.started == nil ? "Start" : "Pause") {
                if session.source == .countdown && timer.wrappedValue.previous >= Double(session.duration) {
                    timer.wrappedValue = Stopwatch()
                }
                timer.wrappedValue.toggle(LiveTime.now)
            }
            Spacer()
            Button("Reset") { timer.wrappedValue = Stopwatch() }
        }
        .buttonStyle(.bordered)
    }
}
