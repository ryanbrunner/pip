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

        WindowGroup("AI Output", id: "ai-output", for: UUID.self) { $taskID in
            if let id = taskID {
                AIOutputView(taskID: id)
                    .environment(store)
                    .preferredColorScheme(.dark)
            }
        }
        .defaultSize(width: 700, height: 500)
    }
}
