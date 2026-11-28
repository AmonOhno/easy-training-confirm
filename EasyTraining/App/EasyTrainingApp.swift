import SwiftData
import SwiftUI

@main
struct EasyTrainingApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [StoredPlan.self, StoredRunSession.self])
    }
}
