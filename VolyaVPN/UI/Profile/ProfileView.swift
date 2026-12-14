import StoreKit
import SwiftUI

struct ProfileView: View {
    @StateObject private var viewModel: ProfileViewModel
    @State private var showDeleteConfirm = false

    init(app: AppModel) {
        _viewModel = StateObject(wrappedValue: ProfileViewModel(app: app))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(Color.volyaPrimary.opacity(0.15))
                    Image(systemName: "person.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.volyaPrimary)
                }
                .frame(width: 88, height: 88)
                .padding(.top, 32)

                Card {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Email")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.volyaOnSurface.opacity(0.6))
                        Text(viewModel.email ?? "—")
                            .font(.system(size: 17, weight: .medium))
                    }
                    .padding(20)
                }
                .padding(.top, 24)

                Card {
                    subscriptionContent.padding(20)
                }
                .padding(.top, 16)

                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    if viewModel.isDeleting {
                        ProgressView().tint(.volyaError)
                    } else {
                        Text("Delete account")
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.volyaError)
                .disabled(viewModel.isDeleting)
                .padding(.top, 32)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .screenBackground()
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toast($viewModel.error)
        .onAppear { viewModel.load() }
        .alert("Delete account?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) { viewModel.deleteAccount() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteMessage)
        }
    }

    private var deleteMessage: String {
        var message = String(localized: "Your account and all associated data will be permanently deleted. This can't be undone.")
        if viewModel.subscription?.provider == SubscriptionDTO.appStoreProvider && viewModel.subscribed == true {
            message += " " + String(localized: "Deleting your account doesn't cancel your App Store subscription — cancel it in your App Store account settings.")
        }
        return message
    }

    @ViewBuilder
    private var subscriptionContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Subscription")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.volyaOnSurface.opacity(0.6))
                .padding(.bottom, 8)

            if viewModel.isLoading && viewModel.subscribed == nil {
                ProgressView().tint(.volyaPrimary)
            } else if viewModel.subscribed == true {
                HStack(spacing: 8) {
                    Circle().fill(Color.volyaConnected).frame(width: 8, height: 8)
                    Text("Active")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.volyaConnected)
                }

                if let plan = viewModel.subscription?.planName {
                    Text("Plan: \(plan)")
                        .font(.subheadline)
                        .foregroundStyle(Color.volyaOnSurface.opacity(0.8))
                        .padding(.top, 8)
                }

                if let subscription = viewModel.subscription, let end = subscription.currentPeriodEnd {
                    let date = ProfileViewModel.formattedDate(end)
                    Text(subscription.cancelAtPeriodEnd ? "Cancels \(date)" as LocalizedStringKey : "Renews \(date)")
                        .font(.subheadline)
                        .foregroundStyle(Color.volyaOnSurface.opacity(0.8))
                        .padding(.top, 4)
                }

                if let subscription = viewModel.subscription, subscription.provider == SubscriptionDTO.appStoreProvider {
                    Button(subscription.cancelAtPeriodEnd ? "Manage subscription" as LocalizedStringKey : "Cancel subscription") {
                        Task { await showManageSubscriptions() }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(subscription.cancelAtPeriodEnd ? Color.volyaPrimary : Color.volyaDisconnected)
                    .padding(.top, 12)
                }
            } else if let usage = viewModel.freeUsage {
                Text("Free plan")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.volyaPrimary)
                Text("\(Gigabytes.format(usage.usedBytes)) of \(Gigabytes.format(usage.capBytes)) GB used this month")
                    .font(.subheadline)
                    .foregroundStyle(Color.volyaOnSurface.opacity(0.8))
                    .padding(.top, 4)
            } else {
                Text("No active subscription")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.volyaDisconnected)
            }
        }
    }

    @MainActor
    private func showManageSubscriptions() async {
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else {
            return
        }
        do {
            try await AppStore.showManageSubscriptions(in: scene)
            viewModel.load()
        } catch {
            viewModel.error = String(localized: "Couldn't open subscription settings")
        }
    }
}
