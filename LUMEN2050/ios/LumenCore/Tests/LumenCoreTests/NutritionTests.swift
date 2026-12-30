import XCTest
@testable import LumenCore

final class NutritionTests: XCTestCase {
    private func profile(_ sex: Sex = .male, weight: Double = 80, goal: Goal = .maintain) -> BodyProfile {
        BodyProfile(sex: sex, age: 30, heightCm: 180, weightKg: weight, goal: goal, activity: .moderate)
    }

    func testMaintenanceMatchesMifflinStJeor() {
        // resting = 800 + 1125 - 150 + 5 = 1780; × 1.55 = 2759
        let targets = NutritionCalculator.targets(for: profile())
        XCTAssertEqual(targets.macros.kcal, 2760)
        XCTAssertEqual(targets.macros.protein, 128)
        let fromMacros = targets.macros.protein * 4 + targets.macros.carbs * 4 + targets.macros.fat * 9
        XCTAssertEqual(fromMacros, 2760, accuracy: 10)
    }

    func testGoalsMoveCaloriesInTheExpectedDirection() {
        XCTAssertEqual(NutritionCalculator.targets(for: profile(goal: .loseFat)).macros.kcal, 2260)
        XCTAssertEqual(NutritionCalculator.targets(for: profile(goal: .buildMuscle)).macros.kcal, 3010)
    }

    func testNeverCutsCaloriesForSomeoneUnderweight() {
        let targets = NutritionCalculator.targets(for: profile(weight: 55, goal: .loseFat))
        XCTAssertTrue(targets.heldAtMaintenance)
        XCTAssertEqual(targets.macros, NutritionCalculator.targets(for: profile(weight: 55)).macros)
    }

    func testCalorieFloor() {
        let small = BodyProfile(sex: .female, age: 80, heightCm: 145, weightKg: 45, goal: .loseFat,
                                activity: .sedentary)
        XCTAssertEqual(NutritionCalculator.targets(for: small).macros.kcal, 1200)
    }
}
