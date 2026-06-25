//
//  RootTabView.swift
//  phoneTroubleshoot
//
//  Bottom tab bar that gives each major area a permanent, thumb-reachable home.
//  Every tab carries a visible text label (seniors rely on labels, not just icons).
//

import SwiftUI

struct RootTabView: View {
    // Defaults to the Fix tab (0). A `-startTab N` launch argument can preselect a tab
    // (used for screenshot/testing); harmless in normal use.
    @State private var selection = UserDefaults.standard.integer(forKey: "startTab")

    var body: some View {
        TabView(selection: $selection) {
            TroubleshootFlowView()
                .tag(0)
                .tabItem {
                    Label("Fix", systemImage: "wrench.and.screwdriver.fill")
                }

            CleanUpView()
                .tag(1)
                .tabItem {
                    Label("Clean Up", systemImage: "sparkles")
                }

            SafetyView()
                .tag(2)
                .tabItem {
                    Label("Safety", systemImage: "shield.lefthalf.filled")
                }

            QueryHistoryView()
                .tag(3)
                .tabItem {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }
        }
        .tint(AppTheme.primaryAction)
    }
}

#Preview {
    RootTabView()
}
