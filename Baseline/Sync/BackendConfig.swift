import Foundation

/// Where the household ledger lives on the server.
///
/// None of these are secrets. The publishable key only identifies the project;
/// what a signed-in user can read or write is decided by the database's Row
/// Level Security, not by this key. Every installed copy of the app contains
/// these values, so they live in source rather than in CI secrets.
enum BackendConfig {

    /// The Supabase project: auth, and the API that PowerSync uploads go through.
    static let supabaseURL = URL(string: "https://pdkoprnfiswltcipdwik.supabase.co")!

    static let supabasePublishableKey = "sb_publishable_D5txBcKCMoIAjgv6LOqEVw_kHRg1Mms"

    /// The PowerSync instance that streams the ledger down to the device.
    static let powerSyncURL = URL(string: "https://6b16c3b6819a635a44fde0d6.powersync.journeyapps.com")!
}
