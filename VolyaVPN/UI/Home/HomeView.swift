import SwiftUI

struct HomeView: View {
    @StateObject private var viewModel: HomeViewModel
    @ObservedObject private var tunnel: TunnelManager
    @Binding private var path: [MainRoute]
    @Environment(\.scenePhase) private var scenePhase
    @State private var showLogoutConfirm = false

    init(app: AppModel, path: Binding<[MainRoute]>) {
        _viewModel = StateObject(wrappedValue: HomeViewModel(app: app))
        _tunnel = ObservedObject(wrappedValue: app.tunnel)
        _path = path
    }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader {
                HeaderIconButton(systemName: "person.crop.circle", label: "Account") {
                    path.append(.profile)
                }
                HeaderIconButton(systemName: "rectangle.portrait.and.arrow.right", label: "Log out") {
                    showLogoutConfirm = true
                }
            }

            Spacer(minLength: 0)

            VStack(spacing: 0) {
                Text(statusTitle)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(statusColor)

                if let serverName = tunnel.connectedServer {
                    HStack(spacing: 8) {
                        if let server = viewModel.server(named: serverName) {
                            FlagView(country: server.country, width: 20)
                        }
                        Text(viewModel.displayName(ofServerNamed: serverName))
                            .font(.subheadline)
                            .foregroundStyle(Color.volyaOnSurface.opacity(0.7))
                    }
                    .padding(.top, 6)
                }

                ConnectButton(
                    state: tunnel.state,
                    inProgress: viewModel.isConnecting,
                    action: { viewModel.toggleConnection() }
                )
                .padding(.top, 48)

                if let usage = viewModel.freeUsage {
                    Text("Free plan · \(Gigabytes.format(usage.usedBytes)) of \(Gigabytes.format(usage.capBytes)) GB used this month")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.volyaOnSurface.opacity(0.7))
                        .padding(.top, 16)
                }

                if viewModel.isSubscribed == false && tunnel.state == .disconnected {
                    Button(viewModel.freeUsage == nil ? "Subscribe to connect" as LocalizedStringKey : "Go Premium — no limits") {
                        viewModel.openPaywall()
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 56, fontSize: 18))
                    .padding(.top, 16)
                }

                ServerSelector(
                    servers: viewModel.servers,
                    selected: viewModel.selectedServer,
                    isLoading: viewModel.isLoadingServers,
                    isEnabled: tunnel.state == .disconnected && !viewModel.isConnecting,
                    isError: viewModel.showServerError,
                    onOpen: { viewModel.refreshServers() },
                    onSelect: { viewModel.select($0) }
                )
                .padding(.top, 48)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 80)

            Spacer(minLength: 0)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .toast($viewModel.error)
        .onAppear { viewModel.refresh() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { viewModel.refresh() }
        }
        .onChange(of: viewModel.paywallRequested) { requested in
            guard requested else { return }
            viewModel.paywallRequested = false
            if path.last != .paywall { path.append(.paywall) }
        }
        .alert("Log out?", isPresented: $showLogoutConfirm) {
            Button("Log out", role: .destructive) { viewModel.logout() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll need to log in again to use the VPN.")
        }
        .alert(
            "Can't reach this location",
            isPresented: Binding(
                get: { viewModel.connectionSuggestion != nil },
                set: { if !$0 { viewModel.connectionSuggestion = nil } }
            ),
            presenting: viewModel.connectionSuggestion
        ) { suggestion in
            if let alternative = suggestion.alternative {
                Button("Switch to \(alternative.displayName)") { viewModel.switchToSuggestion(alternative) }
            }
            Button("Not now", role: .cancel) {}
        } message: { suggestion in
            if let alternative = suggestion.alternative {
                Text("\(suggestion.failedServerName) isn't carrying traffic from your network right now. Connect to \(alternative.displayName) instead?")
            } else {
                Text("\(suggestion.failedServerName) isn't carrying traffic from your network right now. Try a different location.")
            }
        }
    }

    private var statusTitle: LocalizedStringKey {
        switch tunnel.state {
        case .connected: return "Connected"
        case .connecting: return "Connecting…"
        case .disconnected: return "Disconnected"
        }
    }

    private var statusColor: Color {
        switch tunnel.state {
        case .connected: return .volyaConnected
        case .connecting: return .volyaPrimary
        case .disconnected: return .volyaDisconnected
        }
    }
}

private struct ConnectButton: View {
    let state: VpnState
    let inProgress: Bool
    let action: () -> Void

    private var isWorking: Bool { inProgress || state == .connecting }

    private var color: Color {
        if isWorking { return .volyaPrimary }
        return state == .connected ? .volyaConnected : .volyaDisconnected
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(color.opacity(0.15))
                if isWorking {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.volyaPrimary)
                } else {
                    Image(systemName: "power")
                        .font(.system(size: 56, weight: .medium))
                        .foregroundStyle(color)
                }
            }
            .frame(width: 140, height: 140)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .animation(.easeInOut(duration: 0.3), value: color)
        .accessibilityLabel(state == .connected ? Text("Disconnect") : Text("Connect"))
    }
}

private struct ServerSelector: View {
    let servers: [ServerDTO]
    let selected: ServerDTO?
    let isLoading: Bool
    let isEnabled: Bool
    let isError: Bool
    let onOpen: () -> Void
    let onSelect: (ServerDTO) -> Void

    @State private var showPicker = false

    var body: some View {
        Button {
            onOpen()
            showPicker = true
        } label: {
            HStack(spacing: 12) {
                if let selected, !isLoading {
                    FlagView(country: selected.country)
                    Text(selected.displayName)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.volyaOnSurface)
                } else {
                    Text("Select server")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.volyaOnSurface.opacity(0.5))
                }
                Spacer(minLength: 8)
                if isLoading {
                    ProgressView().tint(.volyaPrimary)
                } else {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.volyaOnSurface)
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 72)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.volyaSurface))
            .overlay {
                if isError {
                    RoundedRectangle(cornerRadius: 16).stroke(Color.volyaError, lineWidth: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled || isLoading)
        .opacity(isEnabled ? 1 : 0.5)
        .sheet(isPresented: $showPicker) {
            ServerPickerSheet(servers: servers, selected: selected) { server in
                onSelect(server)
                showPicker = false
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }
}

private struct ServerPickerSheet: View {
    let servers: [ServerDTO]
    let selected: ServerDTO?
    let onSelect: (ServerDTO) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Select server")
                .font(.system(size: 17, weight: .semibold))
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 16)

            if servers.isEmpty {
                ProgressView()
                    .tint(.volyaPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(servers) { server in
                            row(server)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Color.volyaOnSurface)
        .background(Color.volyaBackground.ignoresSafeArea())
    }

    private func row(_ server: ServerDTO) -> some View {
        let isSelected = server.id == selected?.id
        return Button {
            onSelect(server)
        } label: {
            HStack(spacing: 14) {
                FlagView(country: server.country)
                Text(server.displayName)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.volyaOnSurface)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.volyaPrimary)
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 60)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isSelected ? Color.volyaPrimary.opacity(0.18) : Color.volyaSurface)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
