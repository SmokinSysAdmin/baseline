import Foundation
import PowerSync
import Supabase

/// What PowerSync needs from the backend: a token proving who is signed in,
/// and a way to upload local changes.
final class SupabaseConnector: PowerSyncBackendConnectorProtocol {

    private let client: SupabaseClient
    private let uploader: LedgerUploader

    init(client: SupabaseClient = Backend.supabase) {
        self.client = client
        self.uploader = LedgerUploader(client: client)
    }

    /// The current access token, refreshed by the SDK when it has expired.
    /// Throws while offline with an expired token; PowerSync retries later and
    /// the app keeps working from the local database meanwhile.
    func fetchCredentials() async throws -> PowerSyncCredentials? {
        let session = try await client.auth.session
        return PowerSyncCredentials(endpoint: BackendConfig.powerSyncURL.absoluteString, token: session.accessToken)
    }

    func uploadData(database: PowerSyncDatabaseProtocol) async throws {
        try await uploader.uploadNext(from: database)
    }
}
