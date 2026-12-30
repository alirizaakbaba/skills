public struct Macros: Sendable, Equatable {
    public var kcal: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double

    public init(kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }

    public static func + (a: Macros, b: Macros) -> Macros {
        Macros(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat)
    }
}

public struct DailyTargets: Sendable, Equatable {
    public var macros: Macros
    /// True when a weight-loss goal was replaced by maintenance because the person is already underweight.
    public var heldAtMaintenance: Bool
}

public enum NutritionCalculator {
    /// Daily targets from the Mifflin–St Jeor resting energy equation.
    public static func targets(for profile: BodyProfile) -> DailyTargets {
        let sexTerm: Double = profile.sex == .male ? 5 : -161
        let resting = 10 * profile.weightKg + 6.25 * profile.heightCm - 5 * Double(profile.age) + sexTerm
        let spent = resting * profile.activity.multiplier

        let underweight = profile.bodyMassIndex < 18.5
        let held = profile.goal == .loseFat && underweight
        let goal = held ? Goal.maintain : profile.goal

        var kcal = switch goal {
        case .loseFat: spent - min(500, spent * 0.2)
        case .maintain: spent
        case .buildMuscle: spent + 250
        }
        let floor: Double = profile.sex == .male ? 1500 : 1200
        kcal = (max(kcal, floor) / 10).rounded() * 10

        // Protein follows body weight, capped so that very high weights don't inflate it.
        let metres = profile.heightCm / 100
        let referenceWeight = min(profile.weightKg, 27 * metres * metres)
        let protein = (referenceWeight * (goal == .loseFat ? 1.8 : 1.6)).rounded()
        let fat = (kcal * 0.3 / 9).rounded()
        let carbs = max(0, ((kcal - protein * 4 - fat * 9) / 4).rounded())

        return DailyTargets(macros: Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat),
                            heldAtMaintenance: held)
    }
}
