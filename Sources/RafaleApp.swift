import SwiftUI

@main
struct RafaleApp: App {
    @StateObject private var dongle = Dongle()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(dongle)
        }
    }
}
