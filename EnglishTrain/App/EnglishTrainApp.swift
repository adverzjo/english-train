import SwiftUI
import SwiftData

@main
struct EnglishTrainApp: App {
    init() {
        NotificationManager.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(.etNavy)
                .preferredColorScheme(.light)
        }
        .modelContainer(for: [Word.self, UserProfile.self])
    }
}
