import Foundation
import LumenCore
import SwiftData

// Everything is stored on the device. Photos are never saved.

@Model
final class UserProfile {
    var sexRaw: String
    var birthDate: Date
    var heightCm: Double
    var goalRaw: String
    var activityRaw: String
    var daysPerWeek: Int
    var equipmentRaw: String

    init(sex: Sex, birthDate: Date, heightCm: Double, goal: Goal, activity: ActivityLevel,
         daysPerWeek: Int, equipment: Equipment) {
        sexRaw = sex.rawValue
        self.birthDate = birthDate
        self.heightCm = heightCm
        goalRaw = goal.rawValue
        activityRaw = activity.rawValue
        self.daysPerWeek = daysPerWeek
        equipmentRaw = equipment.rawValue
    }

    var sex: Sex {
        get { Sex(rawValue: sexRaw) ?? .female }
        set { sexRaw = newValue.rawValue }
    }
    var goal: Goal {
        get { Goal(rawValue: goalRaw) ?? .maintain }
        set { goalRaw = newValue.rawValue }
    }
    var activity: ActivityLevel {
        get { ActivityLevel(rawValue: activityRaw) ?? .light }
        set { activityRaw = newValue.rawValue }
    }
    var equipment: Equipment {
        get { Equipment(rawValue: equipmentRaw) ?? .bodyweight }
        set { equipmentRaw = newValue.rawValue }
    }

    var age: Int { Self.age(from: birthDate) }

    static func age(from birthDate: Date) -> Int {
        Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 0
    }

    func bodyProfile(weightKg: Double) -> BodyProfile {
        BodyProfile(sex: sex, age: min(age, ProfileLimits.age.upperBound), heightCm: heightCm,
                    weightKg: weightKg, goal: goal, activity: activity)
    }
}

@Model
final class WeightEntry {
    var date: Date
    var kg: Double

    init(kg: Double, date: Date = .now) {
        self.kg = kg
        self.date = date
    }
}

@Model
final class MealEntry {
    var date: Date
    var name: String
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double

    init(items: [FoodResult.Item], date: Date = .now) {
        let total = items.totalMacros
        self.date = date
        name = items.map(\.name).joined(separator: ", ")
        kcal = total.kcal
        protein = total.protein
        carbs = total.carbs
        fat = total.fat
    }

    var macros: Macros { Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat) }
}

enum ScanKind: String {
    case face, body
}

struct StoredBodyScan: Codable {
    var result: BodyResult
    var proportions: Silhouette.Proportions?
}

@Model
final class ScanRecord {
    var date: Date
    var kindRaw: String
    var payload: Data

    init(kind: ScanKind, payload: Data, date: Date = .now) {
        kindRaw = kind.rawValue
        self.payload = payload
        self.date = date
    }

    var face: FaceResult? {
        kindRaw == ScanKind.face.rawValue ? try? JSONDecoder().decode(FaceResult.self, from: payload) : nil
    }
    var bodyScan: StoredBodyScan? {
        kindRaw == ScanKind.body.rawValue ? try? JSONDecoder().decode(StoredBodyScan.self, from: payload) : nil
    }
}

@Model
final class ProgramRecord {
    var date: Date
    var payload: Data

    init(plan: WorkoutPlan, date: Date = .now) throws {
        payload = try JSONEncoder().encode(plan)
        self.date = date
    }

    var plan: WorkoutPlan? { try? JSONDecoder().decode(WorkoutPlan.self, from: payload) }
}

@Model
final class WorkoutLog {
    var date: Date
    var title: String

    init(title: String, date: Date = .now) {
        self.title = title
        self.date = date
    }
}
