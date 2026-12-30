import XCTest
@testable import LumenCore

final class SilhouetteTests: XCTestCase {
    private let torso = Silhouette.Torso(
        leftShoulder: .init(x: 0.4, y: 0.2), rightShoulder: .init(x: 0.6, y: 0.2),
        leftHip: .init(x: 0.45, y: 0.6), rightHip: .init(x: 0.55, y: 0.6))

    /// A 200×200 figure: 60 px shoulders, 40 px waist, 50 px hips, optionally with arms touching the waist.
    private func mask(armsTouching: Bool = false) -> Silhouette.Mask {
        var pixels = [UInt8](repeating: 0, count: 200 * 200)
        for y in 30..<150 {
            let width = y < 70 ? 60 : y < 110 ? (armsTouching ? 90 : 40) : 50
            for x in (100 - width / 2)..<(100 + width / 2) { pixels[y * 200 + x] = 255 }
        }
        return Silhouette.Mask(width: 200, height: 200, pixels: pixels)!
    }

    func testMeasuresRatios() throws {
        let result = try XCTUnwrap(Silhouette.proportions(mask: mask(), torso: torso))
        XCTAssertEqual(result.shoulderToWaist, 1.5, accuracy: 0.001)
        XCTAssertEqual(result.waistToHip, 0.8, accuracy: 0.001)
    }

    func testRefusesWhenArmsHideTheWaist() {
        XCTAssertNil(Silhouette.proportions(mask: mask(armsTouching: true), torso: torso))
    }

    func testRefusesEmptyMaskAndBadSize() {
        let empty = Silhouette.Mask(width: 200, height: 200, pixels: .init(repeating: 0, count: 40_000))!
        XCTAssertNil(Silhouette.proportions(mask: empty, torso: torso))
        XCTAssertNil(Silhouette.Mask(width: 2, height: 2, pixels: [0]))
    }
}
