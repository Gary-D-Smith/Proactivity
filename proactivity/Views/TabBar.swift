//
//  MainTabView.swift
//  proactivity
//
//  Created by Gary Smith on 10/31/25.
//

import SwiftUI

enum Tab {
    case home
    case explore
    case profile
    
    var title: String {
        switch self {
        case .home: return "Home"
        case .explore: return "Explore"
        case .profile: return "Profile"
        }
    }
    
    var icon: String {
        switch self {
        case .home: return "home_icon"
        case .explore: return "explore_icon"
        case .profile: return "profile_icon"
        }
    }
    
    var iconActive: String {
        switch self {
        case .home: return "home_icon_active"
        case .explore: return "explore_icon_active"
        case .profile: return "profile_icon_active"
        }
    }
}

struct TabBar: View {
    @State private var selectedTab: Tab
    @State private var deepLinkFlowHistoryID: UUID?

    init(initialTab: Tab = .home) {
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                HomeView(deepLinkFlowHistoryID: $deepLinkFlowHistoryID)
            }
            .tint(.brand)
            .tag(Tab.home)
            .tabItem {
                Image(selectedTab == .home ? Tab.home.iconActive : Tab.home.icon)
                    .renderingMode(.template)
            }

            NavigationStack {
                ExploreView()
            }
            .tint(.brand)
            .tag(Tab.explore)
            .tabItem {
                Image(selectedTab == .explore ? Tab.explore.iconActive : Tab.explore.icon)
                    .renderingMode(.template)
            }

            NavigationStack {
                ProfileView()
            }
            .tint(.brand)
            .tag(Tab.profile)
            .tabItem {
                Image(selectedTab == .profile ? Tab.profile.iconActive : Tab.profile.icon)
                    .renderingMode(.template)
            }
        }
        .tint(.brandGreen)
        .onOpenURL { url in
            guard url.scheme == "proactivity",
                  url.host == "flow",
                  let idString = url.pathComponents.dropFirst().first,
                  let uuid = UUID(uuidString: idString) else { return }
            selectedTab = .home
            deepLinkFlowHistoryID = uuid
        }
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [Color.black.opacity(0.55), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 90)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
    }
}

#Preview {
    TabBar()
}
