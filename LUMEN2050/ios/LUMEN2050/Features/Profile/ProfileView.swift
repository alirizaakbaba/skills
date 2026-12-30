import LumenCore
import SwiftData
import SwiftUI

struct ProfileView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @AppStorage(ConsentKey.analysis) private var consented = false
    @State private var confirmingDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Bilgilerin") {
                    Picker("Cinsiyet", selection: $profile.sex) {
                        ForEach(Sex.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    LabeledContent("Yaş", value: "\(profile.age)")
                    Stepper("Boy: \(profile.heightCm.whole) cm", value: $profile.heightCm,
                            in: ProfileLimits.heightCm, step: 1)
                }
                Section("Hedefin") {
                    Picker("Hedef", selection: $profile.goal) {
                        ForEach(Goal.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Hareket", selection: $profile.activity) {
                        ForEach(ActivityLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    LabeledContent("Yapay zekâ analizi", value: consented ? "İzin verildi" : "İzin verilmedi")
                    if consented {
                        Button("İzni geri al") { consented = false }
                    }
                } header: {
                    Text("Gizlilik")
                } footer: {
                    Text("İzin verdiğinde, tarama yaparken fotoğrafın ve gerekli bilgilerin analiz için sunucumuza ve Anthropic'e gönderilir. İzin ilk taramada sorulur. Kayıtların yalnızca bu telefonda durur.")
                }
                Section {
                    Button("Tüm verilerimi sil", role: .destructive) { confirmingDelete = true }
                } footer: {
                    Text("LUMEN 2050 tıbbi bir cihaz değildir. Sağlıkla ilgili kararlar için bir uzmana danış.")
                }
            }
            .navigationTitle("Profil")
            .confirmationDialog("Tüm kayıtlar silinsin mi?", isPresented: $confirmingDelete,
                                titleVisibility: .visible) {
                Button("Sil", role: .destructive, action: deleteAll)
            } message: {
                Text("Bu işlem geri alınamaz.")
            }
        }
    }

    private func deleteAll() {
        consented = false
        do {
            try context.delete(model: WeightEntry.self)
            try context.delete(model: MealEntry.self)
            try context.delete(model: ScanRecord.self)
            try context.delete(model: ProgramRecord.self)
            try context.delete(model: WorkoutLog.self)
            try context.delete(model: UserProfile.self)
            try context.save()
        } catch {
            assertionFailure("delete failed: \(error)")
        }
    }
}
