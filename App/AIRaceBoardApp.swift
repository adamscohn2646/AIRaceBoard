import SwiftUI
import AIRaceUI

@main
struct AIRaceBoardApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        #if os(macOS)
        .defaultSize(width: 1440, height: 920)
        #endif
    }
}
