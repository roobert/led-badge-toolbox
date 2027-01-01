import SwiftUI

@main
struct BadgeLiveApp: App {
    @Environment(\.scenePhase) private var phase
    @StateObject private var session = LiveSession(activity: StreamActivity())

    var body: some Scene {
        WindowGroup {
            LiveView(session: session, radio: session.radio, coordinates: session.coordinates)
        }
        .onChange(of: phase, initial: true) { _, state in
            session.setPhase(state)
        }
    }
}
