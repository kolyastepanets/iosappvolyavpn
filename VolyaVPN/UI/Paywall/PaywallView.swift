import SwiftUI

struct PaywallView: View {
    @StateObject private var viewModel: PaywallViewModel
    private let onPurchased: () -> Void

    init(app: AppModel, onPurchased: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: PaywallViewModel(app: app))
        self.onPurchased = onPurchased
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text("Go Premium")
                    .font(.system(size: 22, weight: .bold))
                    .padding(.top, 16)
                Text("An active subscription is required to connect. Choose a plan to unlock unlimited access.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.volyaOnSurface.opacity(0.7))
                    .padding(.top, 8)

                plansSection
                    .padding(.top, 24)

                if viewModel.isPurchasing {
                    HStack(spacing: 8) {
                        ProgressView().tint(.volyaPrimary)
                        Text("Processing purchase…").font(.subheadline)
                    }
                    .padding(.top, 8)
                }

                Text("Already subscribed on the web?")
                    .font(.subheadline)
                    .padding(.top, 24)
                Button {
                    viewModel.refreshEntitlement()
                } label: {
                    HStack(spacing: 8) {
                        if viewModel.isRefreshing {
                            ProgressView().tint(.white)
                            Text("Checking…")
                        } else {
                            Text("Refresh status")
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .buttonStyle(PrimaryButtonStyle(height: 44))
                .fixedSize()
                .disabled(viewModel.isRefreshing)
                .padding(.top, 8)

                Button {
                    viewModel.restorePurchases()
                } label: {
                    if viewModel.isRestoring {
                        ProgressView().tint(.volyaPrimary)
                    } else {
                        Text("Restore purchases")
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.volyaIndigo)
                .disabled(viewModel.isBusy)
                .padding(.top, 16)

                legalFooter
                    .padding(.top, 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { BrandWordmark(size: 20) }
        }
        .toast($viewModel.error, duration: 6)
        .onAppear { viewModel.start() }
        .onChange(of: viewModel.purchased) { purchased in
            if purchased { onPurchased() }
        }
    }

    @ViewBuilder
    private var plansSection: some View {
        if viewModel.isLoading {
            ProgressView()
                .tint(.volyaPrimary)
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 160)
        } else if viewModel.plans.isEmpty {
            Text("Plans are unavailable right now. Please try again later.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
        } else {
            VStack(spacing: 12) {
                ForEach(viewModel.plans) { plan in
                    PlanCard(plan: plan, isEnabled: !viewModel.isBusy) {
                        viewModel.purchase(plan)
                    }
                }
            }
        }
    }

    private var legalFooter: some View {
        VStack(spacing: 8) {
            Text("Payment is charged to your Apple ID. Subscriptions renew automatically unless cancelled at least 24 hours before the end of the current period. Manage or cancel in your App Store account settings.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.volyaOnSurface.opacity(0.5))
            HStack(spacing: 16) {
                Link("Terms of Use", destination: AppConfig.termsURL)
                Link("Privacy Policy", destination: AppConfig.privacyURL)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.volyaIndigo)
        }
    }
}

private struct PlanCard: View {
    let plan: PlanOption
    let isEnabled: Bool
    let onSubscribe: () -> Void

    var body: some View {
        Card(borderColor: plan.badge == nil ? nil : .volyaPrimary) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(plan.title)
                        .font(.system(size: 18, weight: .semibold))
                    Spacer()
                    if let badge = plan.badge {
                        Text(badge)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.volyaPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.volyaPrimary.opacity(0.15)))
                    }
                }
                Text(plan.price)
                    .font(.system(size: 24, weight: .regular))
                    .padding(.top, 4)
                if let intro = plan.introOffer {
                    Text(intro)
                        .font(.subheadline)
                        .foregroundStyle(Color.volyaSecondary)
                        .padding(.top, 4)
                }
                Button("Subscribe", action: onSubscribe)
                    .buttonStyle(PrimaryButtonStyle(height: 44))
                    .disabled(!isEnabled)
                    .padding(.top, 16)
            }
            .padding(20)
        }
    }
}
