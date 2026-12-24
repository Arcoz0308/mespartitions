import SwiftData
import SwiftUI

@main
struct MesPartitionsApp: App {
    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
        .modelContainer(for: [Score.self, ScoreGroup.self])
    }
}
