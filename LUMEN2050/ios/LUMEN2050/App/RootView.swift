import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case today, scan, program, profile
}

struct RootView: View {
    @Query private var profiles: [UserProfile]
    @State private var tab = AppTab.today

    var body: some View {
        Group {
            if let profile = profiles.first {
                TabView(selection: $tab) {
                    Tab("Bugün", systemImage: "sun.max", value: AppTab.today) {
                        HomeView(profile: profile, tab: $tab)
                    }
                    Tab("Tara", systemImage: "viewfinder", value: AppTab.scan) {
                        ScanHubView(profile: profile, tab: $tab)
                    }
                    Tab("Program", systemImage: "figure.strengthtraining.traditional", value: AppTab.program) {
                        ProgramView(profile: profile)
                    }
                    Tab("Profil", systemImage: "person", value: AppTab.profile) {
                        ProfileView(profile: profile)
                    }
                }
                .tabBarMinimizeBehavior(.onScrollDown)
                .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth, value: profiles.isEmpty)
        .tint(Theme.accent)
    }
}
