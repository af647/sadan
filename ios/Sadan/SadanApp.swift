import SwiftUI

@main
struct SadanApp: App {
    @StateObject private var store = ConversationStore()
    var body: some Scene {
        WindowGroup {
            ChatView().environmentObject(store).preferredColorScheme(.dark)
        }
    }
}
