import SwiftUI

@main
struct SadanApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = ConversationStore()

    private let lastLeaveTimeKey = "Sadan.lastLeaveTime"

    var body: some Scene {
        WindowGroup {
            ChatView()
                .environmentObject(store)
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .background:
                        UserDefaults.standard.set(
                            Date().timeIntervalSince1970,
                            forKey: lastLeaveTimeKey
                        )
                    case .active:
                        break
                    case .inactive:
                        break
                    @unknown default:
                        break
                    }
                }
        }
    }
}
