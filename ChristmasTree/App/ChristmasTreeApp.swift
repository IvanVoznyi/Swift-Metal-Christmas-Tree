import SwiftUI

@main
struct ChristmasTreeApp: App {
    var body: some Scene {
        #if os(macOS)
        WindowGroup {
            ContentView()
                .frame(minWidth: 320, minHeight: 280)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 540, height: 960)   // 9:16
        #else
        WindowGroup {
            ContentView()
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
        #endif
    }
}
