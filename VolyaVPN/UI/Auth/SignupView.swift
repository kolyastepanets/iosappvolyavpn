import SwiftUI

struct SignupView: View {
    @ObservedObject var viewModel: AuthViewModel
    let onLogin: () -> Void

    @State private var email = ""
    @State private var password = ""
    @State private var passwordConfirmation = ""

    var body: some View {
        CenteredScrollView {
            VStack(spacing: 0) {
                Text("Create Account")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color.volyaPrimary)
                Spacer().frame(height: 48)

                OutlinedField(title: "Email", text: $email, contentType: .username, keyboard: .emailAddress)
                Spacer().frame(height: 12)
                OutlinedField(title: "Password", text: $password, isSecure: true, contentType: .newPassword)
                Spacer().frame(height: 12)
                OutlinedField(title: "Confirm password", text: $passwordConfirmation, isSecure: true, contentType: .newPassword)
                Spacer().frame(height: 24)

                Button {
                    viewModel.signup(
                        email: email.trimmingCharacters(in: .whitespaces),
                        password: password,
                        passwordConfirmation: passwordConfirmation
                    )
                } label: {
                    if viewModel.isLoading {
                        ProgressView().tint(.white)
                    } else {
                        Text("Sign up")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(viewModel.isLoading || email.isBlank || password.isBlank || passwordConfirmation.isBlank)

                SocialSignInSection(viewModel: viewModel)

                Button("Already have an account?", action: onLogin)
                    .font(.subheadline)
                    .foregroundStyle(Color.volyaOnSurface.opacity(0.7))
                    .padding(.top, 16)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
        }
        .screenBackground()
        .toolbar {
            ToolbarItem(placement: .principal) { BrandWordmark(size: 20) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toast($viewModel.error)
    }
}
