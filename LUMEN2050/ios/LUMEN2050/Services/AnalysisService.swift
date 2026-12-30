import Foundation
import LumenCore
import SwiftUI

#if DEBUG && targetEnvironment(simulator)
/// The simulator has no App Attest; a local development server accepts this token instead.
struct DevelopmentAuthorizer: RequestAuthorizer {
    let token: String
    func headers(path: String, body: Data) async throws -> [String: String] { ["x-lumen-dev-token": token] }
    func reset() async {}
}
#endif

extension AnalysisClient {
    static let live: AnalysisClient = {
        let info = Bundle.main.infoDictionary ?? [:]
        let text = info["LumenAPIBaseURL"] as? String ?? ""
        let baseURL = text.isEmpty ? nil : URL(string: text)
        // Ephemeral: nothing about the photos is cached to disk.
        let session = URLSession(configuration: .ephemeral)

        var authorizer: any RequestAuthorizer = AppAttestAuthorizer(baseURL: baseURL, session: session)
        #if DEBUG && targetEnvironment(simulator)
        authorizer = DevelopmentAuthorizer(token: info["LumenDevToken"] as? String ?? "")
        #endif

        return AnalysisClient(baseURL: baseURL, authorizer: authorizer) { try await session.data(for: $0) }
    }()
}

extension EnvironmentValues {
    @Entry var analysis: AnalysisClient = .live
}

/// The message to show for any failure in an analysis.
func userMessage(for error: Error) -> String {
    (error as? AnalysisError)?.message
        ?? (error as? ScanProblem)?.message
        ?? "Bir sorun oluştu. Lütfen tekrar deneyin."
}
