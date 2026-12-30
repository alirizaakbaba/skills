import SwiftData
import SwiftUI

@main
struct LumenApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: [
                UserProfile.self, WeightEntry.self, MealEntry.self,
                ScanRecord.self, ProgramRecord.self, WorkoutLog.self,
            ])
    }
}
