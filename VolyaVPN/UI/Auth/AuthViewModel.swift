import AuthenticationServices
import Foundation

@MainActor
final class AuthViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var error: String?

    private let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    func login(email: String, password: String) {
        authenticate(defaultMessage: { status in status == 401 ? "Invalid email or password" : "Login failed (\(status))" }) {
            try await self.app.api.login(email: email, password: password)
        }
    }

    func signup(email: String, password: String, passwordConfirmation: String) {
        authenticate(defaultMessage: { status in status == 422 ? "Invalid registration details" : "Signup failed (\(status))" }) {
            try await self.app.api.signup(email: email, password: password, passwordConfirmation: passwordConfirmation)
        }
    }

    func loginWithGoogle() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            do {
                guard let idToken = try await GoogleSignInHelper.idToken() else {
                    isLoading = false
                    return
                }
                isLoading = false
                authenticate(defaultMessage: { status in "Google sign in failed (\(status))" }) {
                    try await self.app.api.googleAuth(idToken: idToken)
                }
            } catch {
                isLoading = false
                self.error = error.localizedDescription
            }
        }
    }

    func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8)
            else {
                error = "Apple sign in failed: no identity token"
                return
            }
            authenticate(defaultMessage: { status in "Apple sign in failed (\(status))" }) {
                try await self.app.api.appleAuth(idToken: idToken)
            }
        case .failure(let failure):
            if let authError = failure as? ASAuthorizationError, authError.code == .canceled { return }
            error = failure.localizedDescription
        }
    }

    private func authenticate(defaultMessage: @escaping (Int) -> String, _ call: @escaping () async throws -> AuthResponse) {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        Task {
            defer { isLoading = false }
            do {
                let response = try await call()
                app.didAuthenticate(email: response.user.email)
            } catch let apiError as APIError {
                if case .http(let status, let message) = apiError {
                    error = message ?? defaultMessage(status)
                } else {
                    error = apiError.localizedDescription
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
