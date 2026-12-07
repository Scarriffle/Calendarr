import SwiftUI

struct MainTabView: View {
    @Environment(AppState.self) var appState
    @State private var menuDestination: MenuDestination? = nil

    var api: CalendarrAPI {
        CalendarrAPI(baseURL: appState.serverURL, token: appState.authToken)
    }

    var body: some View {
        CalendarHostView(api: api, menuDestination: $menuDestination)
            .ignoresSafeArea(edges: .bottom)
            // The side menu's entries open as sheets: the drawer is an overlay
            // on the calendar, not a navigation stack.
            // Each of these brings its own NavigationStack and close button.
            .sheet(item: $menuDestination) { dest in
                switch dest {
                case .groups:   GroupsView(api: api)
                case .accounts: AccountsView(api: api)
                case .profile:  ProfileView(api: api)
                case .settings: SettingsView(api: api)
                case .server:   ServerView()
                }
            }
    }
}
