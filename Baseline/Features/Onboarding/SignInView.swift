import AuthenticationServices
import CryptoKit
import SwiftUI

/// The first screen for someone who is not signed in.
///
/// ## Why sign-in is required at all
/// The ledger is shared with the household and kept on the server, so the app
/// needs to know whose household to open. After the first sign-in the session is
/// kept in the Keychain and the app opens offline like before.
///
/// ## Why Sign in with Apple carries a nonce
/// The app hashes a random value into Apple's request and hands the original to
/// Supabase, which checks that the token Apple returned was minted for this
/// request. Without it, a token captured elsewhere could be replayed.
struct SignInView: View {

    let session: AppSession

    @State private var appleNonce = ""
    @State private var email = ""
    @State private var code = ""
    @State private var codeSent = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(spacing: Spacing.l) {
                    header
                    if let message = session.errorMessage {
                        ErrorBanner(message: message) { session.errorMessage = nil }
                    }
                    providerButtons
                    if BackendConfig.emailSignInEnabled {
                        emailSection
                    }
                    Text("Your household's ledger is kept on Baseline's server so every family member sees the same numbers. It still works offline once you've signed in.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Spacing.screenMargin)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        }
        .disabled(session.isWorking)
        .overlay {
            if session.isWorking { ProgressView() }
        }
    }

    private var header: some View {
        VStack(spacing: Spacing.s) {
            AppWordmark()
            Text("Sign in to open your household's ledger.")
                .font(Typography.body)
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, Spacing.xl)
    }

    private var providerButtons: some View {
        VStack(spacing: Spacing.m) {
            SignInWithAppleButton(.signIn) { request in
                appleNonce = Self.randomNonce()
                request.requestedScopes = [.email]
                request.nonce = Self.sha256(appleNonce)
            } onCompletion: { result in
                handleApple(result)
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 50)

            Button {
                Task { await session.signInWithGoogle() }
            } label: {
                Text("Sign in with Google")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    @ViewBuilder
    private var emailSection: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(codeSent ? "Enter the 6-digit code sent to \(email)" : "Or use your email")
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)
            if codeSent {
                TextField("Code", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .textFieldStyle(.roundedBorder)
                Button("Sign in") {
                    Task { await session.verifyEmailCode(code.trimmingCharacters(in: .whitespaces), for: email) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(code.count < 6)
                Button("Use a different email") {
                    codeSent = false
                    code = ""
                }
                .buttonStyle(QuietButtonStyle())
            } else {
                TextField("you@example.com", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                Button("Email me a code") {
                    Task {
                        codeSent = await session.sendEmailCode(to: email.trimmingCharacters(in: .whitespaces))
                    }
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(!email.contains("@"))
            }
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard
                let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let tokenData = credential.identityToken,
                let token = String(data: tokenData, encoding: .utf8)
            else {
                session.errorMessage = "Apple didn't return a sign-in token. Please try again."
                return
            }
            let nonce = appleNonce
            Task { await session.signInWithApple(idToken: token, nonce: nonce) }
        case .failure(let error):
            session.reportSignInFailure(error)
        }
    }

    private static func randomNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        // A predictable nonce would defeat its purpose; fall back to the
        // system's other secure generator rather than continue without one.
        guard status == errSecSuccess else {
            return (0..<4).map { _ in UUID().uuidString }.joined()
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
