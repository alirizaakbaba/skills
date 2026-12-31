// Mirrors server/src/schemas.ts. Change both together.

public enum Confidence: String, Codable, Sendable {
    case low, medium, high

    public var title: String {
        switch self {
        case .low: "Düşük güven"
        case .medium: "Orta güven"
        case .high: "Yüksek güven"
        }
    }
}

public enum FaceRegion: String, Codable, CaseIterable, Sendable {
    case forehead, eyes, cheeks, nose, lips, jaw

    public var title: String {
        switch self {
        case .forehead: "Alın"
        case .eyes: "Göz çevresi"
        case .cheeks: "Yanaklar"
        case .nose: "Burun"
        case .lips: "Dudaklar"
        case .jaw: "Çene hattı"
        }
    }
}

public struct FaceResult: Codable, Sendable, Equatable {
    public struct Region: Codable, Sendable, Equatable, Identifiable {
        public var region: FaceRegion
        public var score: Int
        public var observation: String
        public var advice: [String]
        public var id: FaceRegion { region }
    }

    public var usable: Bool
    public var rejectionReason: String
    public var regions: [Region]
    public var summary: String

    /// The plain average of the region scores, so the headline number can be checked by eye.
    public var overallScore: Int? {
        guard !regions.isEmpty else { return nil }
        return Int((Double(regions.map(\.score).reduce(0, +)) / Double(regions.count)).rounded())
    }
}

public enum BodyArea: String, Codable, CaseIterable, Sendable {
    case chest, back, shoulders, arms, core, glutes, legs

    public var title: String {
        switch self {
        case .chest: "Göğüs"
        case .back: "Sırt"
        case .shoulders: "Omuz"
        case .arms: "Kol"
        case .core: "Karın ve bel"
        case .glutes: "Kalça"
        case .legs: "Bacak"
        }
    }
}

public struct BodyResult: Codable, Sendable, Equatable {
    public struct FocusArea: Codable, Sendable, Equatable, Identifiable {
        public var area: BodyArea
        public var reason: String
        public var id: BodyArea { area }
    }

    public var usable: Bool
    public var rejectionReason: String
    public var bodyFatLow: Double
    public var bodyFatHigh: Double
    public var confidence: Confidence
    public var proportionNotes: String
    public var focusAreas: [FocusArea]
    public var summary: String
}

public struct FoodResult: Codable, Sendable, Equatable {
    public struct Item: Codable, Sendable, Equatable {
        public var name: String
        public var grams: Double
        public var kcalPer100g: Double
        public var proteinPer100g: Double
        public var carbsPer100g: Double
        public var fatPer100g: Double
        public var confidence: Confidence

        public init(name: String, grams: Double, kcalPer100g: Double, proteinPer100g: Double,
                    carbsPer100g: Double, fatPer100g: Double, confidence: Confidence) {
            self.name = name
            self.grams = grams
            self.kcalPer100g = kcalPer100g
            self.proteinPer100g = proteinPer100g
            self.carbsPer100g = carbsPer100g
            self.fatPer100g = fatPer100g
            self.confidence = confidence
        }

        /// Totals for the current portion; recalculated when the person corrects the grams.
        public var macros: Macros {
            let factor = grams / 100
            return Macros(kcal: kcalPer100g * factor, protein: proteinPer100g * factor,
                          carbs: carbsPer100g * factor, fat: fatPer100g * factor)
        }
    }

    public var usable: Bool
    public var rejectionReason: String
    public var items: [Item]
    public var note: String
}

extension Sequence where Element == FoodResult.Item {
    public var totalMacros: Macros { reduce(Macros()) { $0 + $1.macros } }
}

public struct ProductResult: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        case label, web, catalog

        public var title: String {
            switch self {
            case .label: "Paketin etiketinden okundu"
            case .web: "İnternetten bulundu"
            case .catalog: "Daha önce kaydedilen ürün"
            }
        }
    }

    public var usable: Bool
    public var rejectionReason: String
    /// Empty when there is nothing new to save.
    public var productId: String
    public var brand: String
    public var name: String
    public var packageGrams: Double
    public var kcalPer100g: Double
    public var proteinPer100g: Double
    public var carbsPer100g: Double
    public var fatPer100g: Double
    public var source: Source
    public var sourceUrl: String

    /// The eaten portion, ready to be added to the day.
    public func item(grams: Double) -> FoodResult.Item {
        FoodResult.Item(name: "\(brand) \(name)", grams: grams, kcalPer100g: kcalPer100g,
                        proteinPer100g: proteinPer100g, carbsPer100g: carbsPer100g, fatPer100g: fatPer100g,
                        confidence: source == .web ? .medium : .high)
    }
}

public struct WorkoutPlan: Codable, Sendable, Equatable {
    public struct Exercise: Codable, Sendable, Equatable {
        public var name: String
        public var sets: Int
        public var reps: String
        public var restSeconds: Int
        public var tip: String
    }

    public struct Day: Codable, Sendable, Equatable {
        public var title: String
        public var exercises: [Exercise]
    }

    public var days: [Day]
    public var note: String

    /// The day to train next: days rotate in order as workouts are completed.
    public func nextDayIndex(completedCount: Int) -> Int? {
        days.isEmpty ? nil : completedCount % days.count
    }
}

// MARK: Requests

public struct ImageRequest: Codable, Sendable {
    public var image: String

    public init(image: String) { self.image = image }
}

public struct BodyRequest: Codable, Sendable {
    public var image: String
    public var sex: Sex
    public var age: Int
    public var heightCm: Double
    public var weightKg: Double

    public init(image: String, profile: BodyProfile) {
        self.image = image
        sex = profile.sex
        age = profile.age
        heightCm = profile.heightCm
        weightKg = profile.weightKg
    }
}

public struct ProgramRequest: Codable, Sendable {
    public var goal: Goal
    public var daysPerWeek: Int
    public var equipment: Equipment
    public var sex: Sex
    public var age: Int
    public var heightCm: Double
    public var weightKg: Double
    public var focusAreas: [BodyArea]

    public init(profile: BodyProfile, daysPerWeek: Int, equipment: Equipment, focusAreas: [BodyArea]) {
        goal = profile.goal
        sex = profile.sex
        age = profile.age
        heightCm = profile.heightCm
        weightKg = profile.weightKg
        self.daysPerWeek = daysPerWeek
        self.equipment = equipment
        self.focusAreas = focusAreas
    }
}
