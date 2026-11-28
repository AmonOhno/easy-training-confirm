import SwiftData
import SwiftUI

@main
struct EasyTrainingApp: App {
    @State private var tracker = RunTracker()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(tracker)
                .tint(Theme.accent)
        }
        .modelContainer(for: [StoredPlan.self, StoredRunSession.self])
        .onChange(of: scenePhase, initial: true) { _, phase in
            tracker.scenePhaseChanged(phase)
        }
    }
}
