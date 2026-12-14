import Foundation
import Supabase

/// The one Supabase client the app uses, for sign-in, household setup and
/// uploading local changes.
///
/// Sessions are kept in the Keychain by the SDK, so a signed-in user stays
/// signed in across launches, including launches with no network.
enum Backend {

    /// Where the Google sign-in web page sends the user back to.
    static let authCallbackURL = URL(string: "baseline://auth-callback")!

    static let supabase = SupabaseClient(
        supabaseURL: BackendConfig.supabaseURL,
        supabaseKey: BackendConfig.supabasePublishableKey,
        options: SupabaseClientOptions(
            auth: .init(redirectToURL: authCallbackURL, emitLocalSessionAsInitialSession: true)
        )
    )
}
