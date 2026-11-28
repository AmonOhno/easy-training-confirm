import SwiftUI

@main
struct EasyTrainingApp: App {
    @StateObject private var store = TrainingStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
    }
}
