import SwiftUI

struct RootView: View {
    @Environment(AppState.self) var appState
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("themeMode") private var themeModeRaw = Theme.Mode.system.rawValue

    private var mode: Theme.Mode { Theme.Mode(rawValue: themeModeRaw) ?? .system }

    var body: some View {
        content
            .preferredColorScheme(mode.preferredColorScheme)
            .onAppear {
                Theme.migrateModeIfNeeded()
                Theme.apply(mode: mode, system: systemScheme)
            }
            .onChange(of: themeModeRaw) { _, _ in Theme.apply(mode: mode, system: systemScheme) }
            .onChange(of: systemScheme) { _, _ in Theme.apply(mode: mode, system: systemScheme) }
            // A pull writes the server's colours into the same keys, so the
            // palette has to be laid down again afterwards.
            .onReceive(NotificationCenter.default.publisher(for: .settingsDidChange)) { _ in
                Theme.apply(mode: mode, system: systemScheme)
            }
    }

    @ViewBuilder private var content: some View {
        if !appState.isConfigured {
            ServerSetupView()
        } else if !appState.isLoggedIn {
            LoginView()
        } else {
            MainTabView()
                // Renew an SSO session before it lapses, so a user signed in
                // via a provider is not bounced back to the login screen.
                .task { await OIDCSessionRefresher.refreshIfNeeded(appState) }
        }
    }
}
