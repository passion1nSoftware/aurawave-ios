import SwiftUI

@main
struct AuraWaveApp: App {
    @StateObject private var audio = AuraAudioManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(audio)
                .preferredColorScheme(.dark)
        }
    }
}
