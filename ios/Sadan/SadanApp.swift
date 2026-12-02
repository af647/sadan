import SwiftUI

@main
struct SadanApp: App {
    @StateObject private var store = ConversationStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ChatView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { _, phase in
                    guard phase != .active else { return }
                    store.flushPendingPersistence()
                }
        }
    }
}
