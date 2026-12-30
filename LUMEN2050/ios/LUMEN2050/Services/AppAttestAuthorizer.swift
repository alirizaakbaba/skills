import CryptoKit
import DeviceCheck
import Foundation
import LumenCore

/// Signs every request with a hardware-backed key, so only genuine installs can use the server.
actor AppAttestAuthorizer: RequestAuthorizer {
    private let baseURL: URL?
    private let session: URLSession
    private let service = DCAppAttestService.shared
    private let storageKey = "appAttestKeyID"
    private var registration: Task<String, Error>?

    init(baseURL: URL?, session: URLSession) {
        self.baseURL = baseURL
        self.session = session
    }

    func reset() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        registration = nil
    }

    func headers(path: String, body: Data) async throws -> [String: String] {
        guard service.isSupported else {
            throw AnalysisError.server(code: "unsupported", message: "Bu cihaz güvenli doğrulamayı desteklemiyor.")
        }
        var clientData = Data("\(path)\n".utf8)
        clientData.append(body)
        let hash = Data(SHA256.hash(data: clientData))

        var keyID = try await registeredKey()
        let assertion: Data
        do {
            assertion = try await service.generateAssertion(keyID, clientDataHash: hash)
        } catch let error as DCError where error.code == .invalidKey {
            reset()
            keyID = try await registeredKey()
            assertion = try await service.generateAssertion(keyID, clientDataHash: hash)
        }
        return ["x-lumen-key-id": keyID, "x-lumen-assertion": assertion.base64EncodedString()]
    }

    private func registeredKey() async throws -> String {
        if let saved = UserDefaults.standard.string(forKey: storageKey) { return saved }
        if let registration { return try await registration.value }
        let task = Task { try await register() }
        registration = task
        defer { registration = nil }
        return try await task.value
    }

    private func register() async throws -> String {
        guard let baseURL else { throw AnalysisError.notConfigured }
        struct Challenge: Decodable { let challenge: String }
        let (data, response) = try await session.data(from: baseURL.appendingPathComponent("v1/challenge"))
        try Self.check(response)
        let challenge = try JSONDecoder().decode(Challenge.self, from: data).challenge

        let keyID = try await service.generateKey()
        let attestation = try await service.attestKey(
            keyID, clientDataHash: Data(SHA256.hash(data: Data(challenge.utf8))))

        var request = URLRequest(url: baseURL.appendingPathComponent("v1/attest"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode([
            "keyId": keyID,
            "attestation": attestation.base64EncodedString(),
            "challenge": challenge,
        ])
        let (_, attestResponse) = try await session.data(for: request)
        try Self.check(attestResponse)

        UserDefaults.standard.set(keyID, forKey: storageKey)
        return keyID
    }

    private static func check(_ response: URLResponse) throws {
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw AnalysisError.server(code: "unauthorized", message: "Cihaz doğrulanamadı.")
        }
    }
}
