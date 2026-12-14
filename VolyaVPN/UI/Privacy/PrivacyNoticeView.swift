import SwiftUI

struct PrivacyNoticeView: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            AppHeader()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your privacy")
                        .font(.system(size: 28, weight: .bold))
                        .padding(.top, 16)
                    Text("Before you sign in, here is what VolyaVPN collects and why.")
                        .font(.subheadline)
                        .foregroundStyle(Color.volyaOnSurface.opacity(0.7))
                        .padding(.top, 8)

                    section("We never collect") {
                        item("The websites and apps you use, your DNS queries, or the content of your traffic.")
                    }

                    section("We collect") {
                        item("Email address — to create your account and sign you in.")
                        item("Device model and a VPN key generated on this iPhone — to set up your connection and enforce the device limit. The private key never leaves your iPhone.")
                        item("Total traffic per month — to apply plan limits and plan server capacity.")
                        item("Connection diagnostics: whether a connection worked, network type (Wi-Fi or cellular), app version, and the IP address and country you connected from — to find and fix connection problems. Deleted after 30 days.")
                        item("Connection counts when a session looks like prohibited use such as BitTorrent — only the counts, never the addresses.")
                        item("Subscription status and the App Store transaction ID — to unlock Premium.")
                    }

                    Text("We don't sell your data. You can delete your account and its data at any time in Profile.")
                        .font(.subheadline)
                        .foregroundStyle(Color.volyaOnSurface.opacity(0.8))
                        .padding(.top, 24)

                    Link("Privacy Policy", destination: AppConfig.privacyURL)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.volyaIndigo)
                        .padding(.top, 12)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }

            Button("Continue", action: onContinue)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .screenBackground()
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(.top, 24)
    }

    private func item(_ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(Color.volyaPrimary)
                .frame(width: 6, height: 6)
                .alignmentGuide(.firstTextBaseline) { $0.height / 2 + 5 }
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color.volyaOnSurface.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
