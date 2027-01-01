import ActivityKit
import SwiftUI
import WidgetKit

/// Keep names, coordinates and messages off the Lock Screen.
@main
struct BadgeLiveStatus: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StreamAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "waveform.path.ecg")
                    .font(.largeTitle.bold()).foregroundStyle(.mint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Badge Live").font(.headline)
                    Text(context.state.summary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Badge Live", systemImage: "waveform.path.ecg").foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.summary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Open Live to change or stop the stream.").font(.caption)
                }
            } compactLeading: {
                Image(systemName: context.state.reconnecting > 0 ? "arrow.clockwise" : "waveform.path.ecg")
                    .foregroundStyle(.mint)
            } compactTrailing: {
                Text("\(context.state.total)").monospacedDigit()
            } minimal: {
                Image(systemName: context.state.reconnecting > 0 ? "arrow.clockwise" : "waveform.path.ecg")
                    .foregroundStyle(.mint)
            }
        }
    }
}
