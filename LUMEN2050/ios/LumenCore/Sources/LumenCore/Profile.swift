public enum Sex: String, Codable, CaseIterable, Sendable {
    case female, male

    public var title: String { self == .female ? "Kadın" : "Erkek" }
}

public enum Goal: String, Codable, CaseIterable, Sendable {
    case loseFat, maintain, buildMuscle

    public var title: String {
        switch self {
        case .loseFat: "Yağ azaltmak"
        case .maintain: "Formumu korumak"
        case .buildMuscle: "Kas kazanmak"
        }
    }
}

public enum ActivityLevel: String, Codable, CaseIterable, Sendable {
    case sedentary, light, moderate, active

    public var title: String {
        switch self {
        case .sedentary: "Çoğunlukla oturuyorum"
        case .light: "Biraz hareketliyim"
        case .moderate: "Hareketliyim"
        case .active: "Çok hareketliyim"
        }
    }

    var multiplier: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        }
    }
}

public enum Equipment: String, Codable, CaseIterable, Sendable {
    case gym, dumbbells, bodyweight

    public var title: String {
        switch self {
        case .gym: "Spor salonu"
        case .dumbbells: "Evde dambıl"
        case .bodyweight: "Ekipmansız"
        }
    }
}

/// The ranges the server accepts. The app is for adults only.
public enum ProfileLimits {
    public static let age = 18...100
    public static let heightCm = 120.0...230.0
    public static let weightKg = 35.0...300.0
    public static let daysPerWeek = 2...6
}

public struct BodyProfile: Sendable, Equatable {
    public var sex: Sex
    public var age: Int
    public var heightCm: Double
    public var weightKg: Double
    public var goal: Goal
    public var activity: ActivityLevel

    public init(sex: Sex, age: Int, heightCm: Double, weightKg: Double, goal: Goal, activity: ActivityLevel) {
        self.sex = sex
        self.age = age
        self.heightCm = heightCm
        self.weightKg = weightKg
        self.goal = goal
        self.activity = activity
    }

    public var bodyMassIndex: Double {
        let metres = heightCm / 100
        return weightKg / (metres * metres)
    }
}
