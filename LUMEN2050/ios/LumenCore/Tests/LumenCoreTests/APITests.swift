import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LumenCore

private actor Authorizer: RequestAuthorizer {
    private(set) var resets = 0
    func headers(path: String, body: Data) async throws -> [String: String] { ["x-test": path] }
    func reset() async { resets += 1 }
}

private actor Replies {
    private var queue: [(Int, String)]
    private(set) var requests: [URLRequest] = []
    init(_ queue: [(Int, String)]) { self.queue = queue }
    func next(_ request: URLRequest) -> (Data, URLResponse) {
        requests.append(request)
        let (status, body) = queue.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

final class APITests: XCTestCase {
    private let meal = """
    {"usable":true,"rejectionReason":"","note":"","items":[{"name":"Pilav","grams":200,"kcalPer100g":130,\
    "proteinPer100g":2.7,"carbsPer100g":28,"fatPer100g":0.3,"confidence":"medium"}]}
    """

    private func client(_ replies: Replies, _ authorizer: Authorizer,
                        url: String? = "https://api.example.com") -> AnalysisClient {
        AnalysisClient(baseURL: url.flatMap(URL.init(string:)), authorizer: authorizer) { await replies.next($0) }
    }

    func testDecodesResultAndRecalculatesPortion() async throws {
        let replies = Replies([(200, meal)])
        var result = try await client(replies, Authorizer()).food(.init(image: "abc"))
        XCTAssertEqual(result.items.totalMacros.kcal, 260, accuracy: 0.001)
        result.items[0].grams = 100
        XCTAssertEqual(result.items.totalMacros.carbs, 28, accuracy: 0.001)

        let request = await replies.requests[0]
        XCTAssertEqual(request.url?.absoluteString, "https://api.example.com/v1/analyze/food")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-test"), "/v1/analyze/food")
    }

    func testRegistersAgainWhenServerForgotTheDevice() async throws {
        let replies = Replies([(401, #"{"error":{"code":"unknown_device","message":"x"}}"#), (200, meal)])
        let authorizer = Authorizer()
        _ = try await client(replies, authorizer).food(.init(image: "abc"))
        let resets = await authorizer.resets
        XCTAssertEqual(resets, 1)
    }

    func testSurfacesServerMessageAndMissingConfiguration() async {
        let replies = Replies([(429, #"{"error":{"code":"daily_limit","message":"Doldu"}}"#)])
        do {
            _ = try await client(replies, Authorizer()).food(.init(image: "abc"))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? AnalysisError, .server(code: "daily_limit", message: "Doldu"))
        }
        do {
            _ = try await client(Replies([]), Authorizer(), url: nil).food(.init(image: "abc"))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? AnalysisError, .notConfigured)
        }
    }

    func testLooksUpAndConfirmsProduct() async throws {
        let found = """
        {"usable":true,"rejectionReason":"","productId":"abc","brand":"Marka","name":"Gofret","packageGrams":36,\
        "kcalPer100g":500,"proteinPer100g":6,"carbsPer100g":60,"fatPer100g":26,"source":"web","sourceUrl":""}
        """
        let replies = Replies([(200, found), (200, "{}")])
        let api = client(replies, Authorizer())
        let product = try await api.product(.init(image: "abc"))
        XCTAssertEqual(product.item(grams: 36).macros.kcal, 180, accuracy: 0.001)
        try await api.confirmProduct(product.productId)
        let request = await replies.requests[1]
        XCTAssertEqual(request.url?.path, "/v1/products/confirm")
    }

    func testFaceScoreAndWorkoutRotation() throws {
        let face = try JSONDecoder().decode(FaceResult.self, from: Data("""
        {"usable":true,"rejectionReason":"","summary":"","regions":[
        {"region":"eyes","score":70,"observation":"","advice":[]},
        {"region":"jaw","score":81,"observation":"","advice":[]}]}
        """.utf8))
        XCTAssertEqual(face.overallScore, 76)

        let day = WorkoutPlan.Day(title: "A", exercises: [])
        let plan = WorkoutPlan(days: [day, day, day], note: "")
        XCTAssertEqual(plan.nextDayIndex(completedCount: 4), 1)
        XCTAssertNil(WorkoutPlan(days: [], note: "").nextDayIndex(completedCount: 0))
    }
}
