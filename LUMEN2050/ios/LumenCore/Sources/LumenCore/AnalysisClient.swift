import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Proves to the server that a request comes from a genuine copy of the app.
public protocol RequestAuthorizer: Sendable {
    func headers(path: String, body: Data) async throws -> [String: String]
    /// Forget stored credentials, so the next call registers again.
    func reset() async
}

public enum AnalysisError: Error, Equatable {
    case notConfigured
    case offline
    case server(code: String, message: String)
    case invalidResponse

    public var message: String {
        switch self {
        case .notConfigured: "Analiz sunucusu henüz ayarlanmamış."
        case .offline: "İnternet bağlantısı kurulamadı."
        case .server(_, let message): message
        case .invalidResponse: "Sunucudan anlaşılır bir yanıt alınamadı."
        }
    }
}

public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

public struct AnalysisClient: Sendable {
    private let baseURL: URL?
    private let authorizer: any RequestAuthorizer
    private let transport: Transport

    public init(baseURL: URL?, authorizer: any RequestAuthorizer, transport: @escaping Transport) {
        self.baseURL = baseURL
        self.authorizer = authorizer
        self.transport = transport
    }

    public func face(_ request: ImageRequest) async throws -> FaceResult {
        try await post("/v1/analyze/face", request)
    }

    public func body(_ request: BodyRequest) async throws -> BodyResult {
        try await post("/v1/analyze/body", request)
    }

    public func food(_ request: ImageRequest) async throws -> FoodResult {
        try await post("/v1/analyze/food", request)
    }

    public func product(_ request: ImageRequest) async throws -> ProductResult {
        try await post("/v1/analyze/product", request)
    }

    /// Saves a looked-up product so the next scan finds it without searching.
    public func confirmProduct(_ id: String) async throws {
        let _: Empty = try await post("/v1/products/confirm", ["productId": id])
    }

    private struct Empty: Decodable {}

    public func program(_ request: ProgramRequest) async throws -> WorkoutPlan {
        try await post("/v1/program", request)
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let code: String; let message: String }
        let error: Detail
    }

    private func post<Response: Decodable>(_ path: String, _ value: some Encodable) async throws -> Response {
        guard let baseURL else { throw AnalysisError.notConfigured }
        let body = try JSONEncoder().encode(value)
        do {
            return try await send(baseURL, path, body)
        } catch AnalysisError.server(code: "unknown_device", _) {
            // The server lost this device's key (or it is a new server): register once more.
            await authorizer.reset()
            return try await send(baseURL, path, body)
        }
    }

    private func send<Response: Decodable>(_ baseURL: URL, _ path: String, _ body: Data) async throws -> Response {
        var request = URLRequest(url: baseURL.appendingPathComponent(String(path.dropFirst())))
        request.httpMethod = "POST"
        request.timeoutInterval = 100
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in try await authorizer.headers(path: path, body: body) {
            request.setValue(value, forHTTPHeaderField: name)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AnalysisError.offline
        }

        guard let http = response as? HTTPURLResponse else { throw AnalysisError.invalidResponse }
        guard http.statusCode == 200 else {
            if let failure = try? JSONDecoder().decode(ErrorBody.self, from: data) {
                throw AnalysisError.server(code: failure.error.code, message: failure.error.message)
            }
            throw AnalysisError.invalidResponse
        }
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw AnalysisError.invalidResponse
        }
    }
}
