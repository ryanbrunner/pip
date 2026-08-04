import SwiftUI

@main
struct PipApp: App {
    @State private var store = TodoStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 600)

        WindowGroup("AI Output", for: UUID.self) { $taskID in
            AIOutputWindowView(taskID: taskID ?? UUID())
                .environment(store)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 700, height: 500)
    }
}
