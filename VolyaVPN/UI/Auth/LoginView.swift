import AuthenticationServices
import SwiftUI

struct LoginView: View {
    @ObservedObject var viewModel: AuthViewModel
    let onSignup: () -> Void

    @State private var email = ""
    @State private var password = ""

    var body: some View {
        VStack(spacing: 0) {
            AppHeader()
            CenteredScrollView {
                VStack(spacing: 0) {
                    OutlinedField(title: "Email", text: $email, contentType: .username, keyboard: .emailAddress)
                    Spacer().frame(height: 12)
                    OutlinedField(title: "Password", text: $password, isSecure: true, contentType: .password)
                    Spacer().frame(height: 24)

                    Button {
                        viewModel.login(email: email.trimmingCharacters(in: .whitespaces), password: password)
                    } label: {
                        if viewModel.isLoading {
                            ProgressView().tint(.white)
                        } else {
                            Text("Log in")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(viewModel.isLoading || email.isBlank || password.isBlank)

                    SocialSignInSection(viewModel: viewModel)

                    Button("Don't have an account?", action: onSignup)
                        .font(.subheadline)
                        .foregroundStyle(Color.volyaOnSurface.opacity(0.7))
                        .padding(.top, 16)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
            }
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .toast($viewModel.error)
    }
}

struct SocialSignInSection: View {
    @ObservedObject var viewModel: AuthViewModel

    var body: some View {
        VStack(spacing: 12) {
            OrDivider().padding(.vertical, 4)

            Button { viewModel.loginWithGoogle() } label: {
                HStack(spacing: 12) {
                    Image("GoogleLogo")
                        .resizable()
                        .frame(width: 20, height: 20)
                    Text("Continue with Google")
                }
            }
            .buttonStyle(OutlinedButtonStyle())
            .disabled(viewModel.isLoading)

            SignInWithAppleButton(.continue) { request in
                request.requestedScopes = [.email]
            } onCompletion: { result in
                viewModel.handleApple(result)
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 48)
            .clipShape(Capsule())
            .disabled(viewModel.isLoading)
        }
        .padding(.top, 16)
    }
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
