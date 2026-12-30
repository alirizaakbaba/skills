import LumenCore
import SwiftData
import SwiftUI

struct FoodScanView: View {
    @Environment(\.analysis) private var analysis
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScanFlow(title: "Yemek taraması",
                 guidance: "Tabağın tamamı görünsün.",
                 camera: .back) { photo -> FoodResult in
            let result = try await analysis.food(ImageRequest(image: ImagePreparation.base64JPEG(photo)))
            guard result.usable, !result.items.isEmpty else {
                throw ScanProblem(message: result.usable ? "Yiyecek bulunamadı." : result.rejectionReason)
            }
            return result
        } result: { $result in
            let total = result.items.totalMacros
            Card("Toplam") {
                Text("\(total.kcal.whole) kcal")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                HStack {
                    macro("Protein", total.protein)
                    macro("Karbonhidrat", total.carbs)
                    macro("Yağ", total.fat)
                }
            }
            ForEach(Array(result.items.enumerated()), id: \.offset) { index, item in
                Card {
                    HStack {
                        Text(item.name).font(.headline)
                        Spacer()
                        Button("Çıkar", systemImage: "trash", role: .destructive) {
                            guard result.items.indices.contains(index) else { return }
                            withAnimation { _ = result.items.remove(at: index) }
                        }
                        .labelStyle(.iconOnly)
                    }
                    Stepper("\(item.grams.whole) g") {
                        guard result.items.indices.contains(index) else { return }
                        withAnimation { result.items[index].grams = min(3000, item.grams + 10) }
                    } onDecrement: {
                        guard result.items.indices.contains(index) else { return }
                        withAnimation { result.items[index].grams = max(10, item.grams - 10) }
                    }
                    Text("\(item.macros.kcal.whole) kcal · \(item.confidence.title)")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            if !result.note.isEmpty { EstimateNote(text: result.note) }
            EstimateNote(text: "Değerler fotoğraftan tahmindir. Gramajı düzeltirsen hesap güncellenir.")
            PrimaryButton(title: "Güne ekle", systemImage: "plus") {
                context.insert(MealEntry(items: result.items))
                dismiss()
            }
            .disabled(result.items.isEmpty)
        }
    }

    private func macro(_ title: String, _ grams: Double) -> some View {
        VStack(spacing: 2) {
            Text("\(grams.whole) g").font(.title3.weight(.semibold)).contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
