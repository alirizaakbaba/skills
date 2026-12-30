import LumenCore
import SwiftData
import SwiftUI

struct OnboardingView: View {
    @Environment(\.modelContext) private var context

    @State private var step = 0
    @State private var sex: Sex?
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -25, to: .now) ?? .now
    @State private var heightText = ""
    @State private var weightText = ""
    @State private var goal: Goal?
    @State private var activity: ActivityLevel?
    @State private var daysPerWeek = 3
    @State private var equipment = Equipment.gym

    private var height: Double? { Self.number(heightText, in: ProfileLimits.heightCm) }
    private var weight: Double? { Self.number(weightText, in: ProfileLimits.weightKg) }
    private var isAdult: Bool { UserProfile.age(from: birthDate) >= ProfileLimits.age.lowerBound }

    private static func number(_ text: String, in range: ClosedRange<Double>) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".")).flatMap { range.contains($0) ? $0 : nil }
    }

    private var canContinue: Bool {
        switch step {
        case 1: sex != nil && height != nil && weight != nil && isAdult
        case 2: goal != nil && activity != nil
        default: true
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                switch step {
                case 0: welcome
                case 1: basics
                case 2: goals
                default: training
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientBackground())
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: step == 3 ? "Başla" : "Devam", action: advance)
                    .disabled(!canContinue)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
            }
            .toolbar {
                if step > 0 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Geri", systemImage: "chevron.left") { withAnimation(.smooth) { step -= 1 } }
                    }
                }
            }
        }
    }

    private var welcome: some View {
        Section {
            VStack(spacing: 16) {
                Image(systemName: "sparkles")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 120, height: 120)
                    .glassEffect(.regular, in: .circle)
                Text("LUMEN 2050").font(.largeTitle.weight(.bold))
                Text("Yüzünü, vücudunu ve yemeğini tara. Gelişimini tek ekrandan izle.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
        }
        .listRowBackground(Color.clear)
    }

    @ViewBuilder private var basics: some View {
        Section("Seni tanıyalım") {
            Picker("Cinsiyet", selection: $sex) {
                Text("Seç").tag(Sex?.none)
                ForEach(Sex.allCases, id: \.self) { Text($0.title).tag(Sex?.some($0)) }
            }
            DatePicker("Doğum tarihi", selection: $birthDate, in: ...Date.now, displayedComponents: .date)
            TextField("Boy (cm)", text: $heightText).keyboardType(.decimalPad)
            TextField("Kilo (kg)", text: $weightText).keyboardType(.decimalPad)
        }
        if !isAdult {
            Section {
                Text("LUMEN 2050 yalnızca 18 yaş ve üzeri içindir.").foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder private var goals: some View {
        Section("Hedefin") {
            Picker("Hedef", selection: $goal) {
                ForEach(Goal.allCases, id: \.self) { Text($0.title).tag(Goal?.some($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        Section("Günün nasıl geçiyor?") {
            Picker("Hareket", selection: $activity) {
                ForEach(ActivityLevel.allCases, id: \.self) { Text($0.title).tag(ActivityLevel?.some($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    private var training: some View {
        Section("Antrenman") {
            Stepper("Haftada \(daysPerWeek) gün", value: $daysPerWeek, in: ProfileLimits.daysPerWeek)
            Picker("Ekipman", selection: $equipment) {
                ForEach(Equipment.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
    }

    private func advance() {
        guard step == 3 else {
            withAnimation(.smooth) { step += 1 }
            return
        }
        guard let sex, let height, let weight, let goal, let activity, isAdult else { return }
        context.insert(WeightEntry(kg: weight))
        context.insert(UserProfile(sex: sex, birthDate: birthDate, heightCm: height, goal: goal,
                                   activity: activity, daysPerWeek: daysPerWeek, equipment: equipment))
    }
}
