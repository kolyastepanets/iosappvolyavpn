import GoogleSignIn
import SwiftUI

@main
struct VolyaApp: App {
    @StateObject private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                .preferredColorScheme(.dark)
                .tint(.volyaPrimary)
                .task { await app.start() }
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        app.tunnel.refreshStatus()
                    }
                }
        }
    }
}

struct RootView: View {
    @ObservedObject var app: AppModel

    var body: some View {
        Group {
            if !app.hasAcceptedPrivacyNotice {
                PrivacyNoticeView { app.acceptPrivacyNotice() }
            } else if app.isAuthenticated {
                MainFlow(app: app)
            } else {
                AuthFlow(app: app)
            }
        }
        .animation(.default, value: app.isAuthenticated)
        .animation(.default, value: app.hasAcceptedPrivacyNotice)
    }
}

enum MainRoute: Hashable {
    case paywall
    case profile
}

private struct MainFlow: View {
    @ObservedObject var app: AppModel
    @State private var path: [MainRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(app: app, path: $path)
                .navigationDestination(for: MainRoute.self) { route in
                    switch route {
                    case .paywall:
                        PaywallView(app: app) { path.removeAll { $0 == .paywall } }
                    case .profile:
                        ProfileView(app: app)
                    }
                }
        }
    }
}

private struct AuthFlow: View {
    @StateObject private var viewModel: AuthViewModel
    @State private var showSignup = false

    init(app: AppModel) {
        _viewModel = StateObject(wrappedValue: AuthViewModel(app: app))
    }

    var body: some View {
        NavigationStack {
            LoginView(viewModel: viewModel, onSignup: { showSignup = true })
                .navigationDestination(isPresented: $showSignup) {
                    SignupView(viewModel: viewModel, onLogin: { showSignup = false })
                }
        }
    }
}
