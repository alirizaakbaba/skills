import LumenCore
import SwiftData
import SwiftUI

struct ProgramView: View {
    @Bindable var profile: UserProfile

    @Query(sort: \ProgramRecord.date, order: .reverse) private var programs: [ProgramRecord]
    @Query(sort: \WorkoutLog.date, order: .reverse) private var workouts: [WorkoutLog]
    @Query(sort: \WeightEntry.date, order: .reverse) private var weights: [WeightEntry]
    @Query(sort: \ScanRecord.date, order: .reverse) private var scans: [ScanRecord]
    @Environment(\.analysis) private var analysis
    @Environment(\.modelContext) private var context
    @AppStorage(ConsentKey.analysis) private var consented = false

    @State private var creating = false
    @State private var showingSetup = false
    @State private var showingConsent = false
    @State private var errorMessage: String?

    private var focusAreas: [BodyArea] {
        scans.lazy.compactMap(\.bodyScan).first?.result.focusAreas.map(\.area) ?? []
    }

    var body: some View {
        NavigationStack {
            Page {
                if let record = programs.first, let plan = record.plan, !showingSetup {
                    planView(plan, since: record.date)
                } else {
                    setup
                }
            }
            .navigationTitle("Program")
        }
        .sheet(isPresented: $showingConsent) {
            ConsentView {
                consented = true
                create()
            }
        }
        .alert("Program oluşturulamadı", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("Tamam", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder private var setup: some View {
        Card("Sana göre haftalık program") {
            Stepper("Haftada \(profile.daysPerWeek) gün", value: $profile.daysPerWeek, in: ProfileLimits.daysPerWeek)
            Picker("Ekipman", selection: $profile.equipment) {
                ForEach(Equipment.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            LabeledContent("Hedef", value: profile.goal.title)
            if focusAreas.isEmpty {
                Text("Vücut taraması yaparsan program odak bölgelerine göre hazırlanır.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                LabeledContent("Odak", value: focusAreas.map(\.title).joined(separator: ", "))
            }
        }
        if creating {
            ProgressView("Programın hazırlanıyor…").padding()
        } else {
            PrimaryButton(title: "Programı oluştur", systemImage: "sparkles") {
                if consented { create() } else { showingConsent = true }
            }
            if showingSetup {
                Button("Vazgeç") { withAnimation { showingSetup = false } }.buttonStyle(.glass)
            }
        }
    }

    @ViewBuilder private func planView(_ plan: WorkoutPlan, since: Date) -> some View {
        let completed = workouts.filter { $0.date >= since }.count
        let next = plan.nextDayIndex(completedCount: completed)
        let doneToday = workouts.contains { Calendar.current.isDateInToday($0.date) }

        ForEach(plan.days.indices, id: \.self) { index in
            let day = plan.days[index]
            Card {
                DayView(day: day, isNext: index == next)
                if index == next {
                    if doneToday {
                        Label("Bugün antrenman yaptın", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        PrimaryButton(title: "Antrenmanı tamamladım", systemImage: "checkmark") {
                            withAnimation { context.insert(WorkoutLog(title: day.title)) }
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: completed)
        EstimateNote(text: plan.note)
        Button("Yeni program oluştur") { withAnimation { showingSetup = true } }
            .buttonStyle(.glass)
    }

    private func create() {
        guard let weight = weights.first?.kg else { return }
        creating = true
        let request = ProgramRequest(profile: profile.bodyProfile(weightKg: weight),
                                     daysPerWeek: profile.daysPerWeek,
                                     equipment: profile.equipment,
                                     focusAreas: focusAreas)
        Task {
            defer { creating = false }
            do {
                let plan = try await analysis.program(request)
                let record = try ProgramRecord(plan: plan)
                context.insert(record)
                withAnimation { showingSetup = false }
            } catch {
                errorMessage = userMessage(for: error)
            }
        }
    }
}

private struct DayView: View {
    let day: WorkoutPlan.Day
    let isNext: Bool
    @State private var expanded: Bool?

    var body: some View {
        DisclosureGroup(isExpanded: Binding(get: { expanded ?? isNext }, set: { expanded = $0 })) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(day.exercises.indices, id: \.self) { index in
                    let exercise = day.exercises[index]
                    VStack(alignment: .leading, spacing: 3) {
                        Text(exercise.name).fontWeight(.semibold)
                        Text("\(exercise.sets) set × \(exercise.reps) · \(exercise.restSeconds) sn dinlenme")
                            .font(.subheadline)
                        Text(exercise.tip).font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 12)
        } label: {
            VStack(alignment: .leading) {
                if isNext { Text("Sırada").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent) }
                Text(day.title).font(.headline).foregroundStyle(.primary)
            }
        }
    }
}
