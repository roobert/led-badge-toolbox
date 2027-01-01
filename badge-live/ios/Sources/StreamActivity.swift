import ActivityKit

/// One local Live Activity per app. Only the number of badges reaches the widget.
@MainActor
final class StreamActivity {
    private typealias Indicator = Activity<StreamAttributes>
    private var current: Indicator?
    private var lastState: StreamAttributes.ContentState?

    init() {
        // A terminated process cannot still own an active stream.
        for stale in Indicator.activities {
            Task { await stale.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func sync(_ state: StreamAttributes.ContentState, foreground: Bool) {
        guard state.total > 0 else {
            if let current { Task { await current.end(nil, dismissalPolicy: .immediate) } }
            current = nil
            lastState = nil
            return
        }
        let content = ActivityContent(state: state, staleDate: nil)
        if let current {
            // Respect a person dismissing the indicator during the stream.
            guard state != lastState, current.activityState == .active else { return }
            Task { await current.update(content) }
        } else if foreground && ActivityAuthorizationInfo().areActivitiesEnabled {
            current = try? Indicator.request(attributes: StreamAttributes(), content: content, pushType: nil)
        }
        lastState = state
    }
}
