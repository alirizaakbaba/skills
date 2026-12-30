import Charts
import LumenCore
import SwiftData
import SwiftUI

struct HomeView: View {
    let profile: UserProfile
    @Binding var tab: AppTab

    @Query(sort: \MealEntry.date, order: .reverse) private var meals: [MealEntry]
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query(sort: \ScanRecord.date, order: .reverse) private var scans: [ScanRecord]
    @Query(sort: \ProgramRecord.date, order: .reverse) private var programs: [ProgramRecord]
    @Query(sort: \WorkoutLog.date, order: .reverse) private var workouts: [WorkoutLog]
    @Environment(\.modelContext) private var context
    @State private var addingWeight = false

    private var todaysMeals: [MealEntry] {
        meals.filter { Calendar.current.isDateInToday($0.date) }
    }

    var body: some View {
        NavigationStack {
            Page {
                if let weight = weights.last?.kg {
                    nutrition(NutritionCalculator.targets(for: profile.bodyProfile(weightKg: weight)))
                }
                training
                mealList
                weightCard
                scanCard
            }
            .navigationTitle("Bugün")
            .navigationSubtitle(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        }
        .sheet(isPresented: $addingWeight) {
            AddWeightView(initial: weights.last?.kg ?? 70)
                .presentationDetents([.medium])
        }
    }

    private func nutrition(_ targets: DailyTargets) -> some View {
        let eaten = todaysMeals.reduce(Macros()) { $0 + $1.macros }
        let goal = targets.macros
        let remaining = goal.kcal - eaten.kcal
        return Card("Beslenme") {
            ProgressRing(fraction: eaten.kcal / goal.kcal) {
                VStack(spacing: 2) {
                    Text(abs(remaining).whole)
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                    Text(remaining >= 0 ? "kcal kaldı" : "kcal fazla")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(width: 180, height: 180)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)

            LabeledBar(title: "Protein", value: "\(eaten.protein.whole) / \(goal.protein.whole) g",
                       fraction: eaten.protein / goal.protein)
            LabeledBar(title: "Karbonhidrat", value: "\(eaten.carbs.whole) / \(goal.carbs.whole) g",
                       fraction: goal.carbs > 0 ? eaten.carbs / goal.carbs : 0)
            LabeledBar(title: "Yağ", value: "\(eaten.fat.whole) / \(goal.fat.whole) g",
                       fraction: eaten.fat / goal.fat)
            Text(targets.heldAtMaintenance
                 ? "Kilon boyuna göre düşük olduğu için kalori azaltmıyoruz. Bir uzmana danışmanı öneririz."
                 : "Hedefin: \(profile.goal.title.lowercased(with: Locale(identifier: "tr_TR"))) · \(goal.kcal.whole) kcal")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var training: some View {
        Card("Antrenman") {
            if let plan = programs.first?.plan,
               let index = plan.nextDayIndex(completedCount: completedSinceProgram) {
                if workouts.contains(where: { Calendar.current.isDateInToday($0.date) }) {
                    Label("Bugünkü antrenman tamam", systemImage: "checkmark.circle.fill")
                } else {
                    Text("Sırada: \(plan.days[index].title)")
                }
                Button("Programı aç") { tab = .program }.buttonStyle(.glass)
            } else {
                Text("Henüz bir programın yok.").foregroundStyle(.secondary)
                Button("Program oluştur") { tab = .program }.buttonStyle(.glass)
            }
        }
    }

    private var completedSinceProgram: Int {
        guard let start = programs.first?.date else { return 0 }
        return workouts.filter { $0.date >= start }.count
    }

    @ViewBuilder private var mealList: some View {
        Card("Öğünler") {
            if todaysMeals.isEmpty {
                Text("Bugün henüz öğün eklemedin.").foregroundStyle(.secondary)
                Button("Yemek tara") { tab = .scan }.buttonStyle(.glass)
            } else {
                ForEach(todaysMeals) { meal in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(meal.name).lineLimit(2)
                            Text(meal.date, style: .time).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(meal.kcal.whole) kcal").foregroundStyle(.secondary)
                        Menu("Seçenekler", systemImage: "ellipsis") {
                            Button("Sil", systemImage: "trash", role: .destructive) {
                                withAnimation { context.delete(meal) }
                            }
                        }
                        .labelStyle(.iconOnly)
                    }
                }
            }
        }
    }

    private var weightCard: some View {
        Card("Gelişim") {
            if let first = weights.first, let last = weights.last {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(last.kg.oneDecimal) kg").font(.title.weight(.bold))
                    Spacer()
                    if weights.count > 1 {
                        let change = last.kg - first.kg
                        Text("Başlangıçtan beri \(change >= 0 ? "+" : "−")\(abs(change).oneDecimal) kg")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if weights.count > 1 {
                    Chart(weights) { entry in
                        LineMark(x: .value("Tarih", entry.date), y: .value("Kilo", entry.kg))
                            .interpolationMethod(.monotone)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXAxis(.hidden)
                    .frame(height: 80)
                }
            }
            Button("Kilo ekle") { addingWeight = true }.buttonStyle(.glass)
        }
    }

    @ViewBuilder private var scanCard: some View {
        let face = scans.lazy.compactMap(\.face).first
        let bodyScan = scans.lazy.compactMap(\.bodyScan).first
        if face != nil || bodyScan != nil {
            Card("Son taramalar") {
                if let face, let score = face.overallScore {
                    NavigationLink {
                        Page { FaceResultContent(result: face) }.navigationTitle("Yüz taraması")
                    } label: {
                        LabeledContent("Yüz bakım puanı", value: "\(score)")
                    }
                }
                if let bodyScan {
                    NavigationLink {
                        Page { BodyResultContent(scan: bodyScan) }.navigationTitle("Vücut taraması")
                    } label: {
                        LabeledContent("Tahmini yağ oranı",
                                       value: "%\(bodyScan.result.bodyFatLow.whole)–\(bodyScan.result.bodyFatHigh.whole)")
                    }
                }
            }
        }
    }
}

struct AddWeightView: View {
    @State private var kg: Double
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    init(initial: Double) {
        _kg = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text("\(kg.oneDecimal) kg")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                Stepper("Kilo") {
                    withAnimation { kg = min(ProfileLimits.weightKg.upperBound, kg + 0.1) }
                } onDecrement: {
                    withAnimation { kg = max(ProfileLimits.weightKg.lowerBound, kg - 0.1) }
                }
                .labelsHidden()
                Slider(value: $kg, in: ProfileLimits.weightKg, step: 0.5)
                    .accessibilityLabel("Kilo")
                PrimaryButton(title: "Kaydet") {
                    context.insert(WeightEntry(kg: kg))
                    dismiss()
                }
            }
            .padding(24)
            .navigationTitle("Kilo ekle")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
