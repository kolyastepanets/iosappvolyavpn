import GoogleSignIn
import UIKit

enum GoogleSignInHelper {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    @MainActor
    static func idToken() async throws -> String? {
        guard let clientID = AppConfig.googleClientID else {
            throw Failure(message: String(localized: "Google Sign-In isn't configured for this build"))
        }
        guard let presenter = topViewController() else {
            throw Failure(message: String(localized: "Google sign in failed: no window to present from"))
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let token = result.user.idToken?.tokenString else {
                throw Failure(message: String(localized: "Google sign in failed: no ID token returned"))
            }
            return token
        } catch let error as GIDSignInError where error.code == .canceled {
            return nil
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure(message: String(localized: "Google sign in failed: \(error.localizedDescription)"))
        }
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }
}
