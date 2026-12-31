import LumenCore
import SwiftData
import SwiftUI

struct ProductScanView: View {
    @Environment(\.analysis) private var analysis

    var body: some View {
        ScanFlow(title: "Paketli ürün",
                 guidance: "Paketin ön yüzünü çek. Bulunamazsa besin tablosunu çek.",
                 camera: .back) { photo -> ProductResult in
            let result = try await analysis.product(ImageRequest(image: ImagePreparation.base64JPEG(photo)))
            guard result.usable else { throw ScanProblem(message: result.rejectionReason) }
            return result
        } result: { $result in
            ProductResultContent(product: result)
        }
    }
}

private struct ProductResultContent: View {
    let product: ProductResult

    @State private var grams = 0.0
    @Environment(\.analysis) private var analysis
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let item = product.item(grams: grams)
        let eaten = item.macros
        Card {
            Text(product.brand).font(.subheadline).foregroundStyle(.secondary)
            Text(product.name).font(.title2.weight(.bold))
            Text(product.source.title).font(.footnote).foregroundStyle(.secondary)
            if let url = URL(string: product.sourceUrl), url.scheme == "https" {
                Link("Kaynağı aç", destination: url).font(.footnote)
            }
        }
        Card("100 gramda") {
            LabeledContent("Kalori", value: "\(product.kcalPer100g.whole) kcal")
            LabeledContent("Protein", value: "\(product.proteinPer100g.oneDecimal) g")
            LabeledContent("Karbonhidrat", value: "\(product.carbsPer100g.oneDecimal) g")
            LabeledContent("Yağ", value: "\(product.fatPer100g.oneDecimal) g")
        }
        Card("Ne kadar yedin?") {
            Stepper("\(grams.whole) g") {
                withAnimation { grams = min(3000, grams + 5) }
            } onDecrement: {
                withAnimation { grams = max(5, grams - 5) }
            }
            Text("\(eaten.kcal.whole) kcal")
                .font(.title.weight(.bold))
                .contentTransition(.numericText())
        }
        .onAppear {
            if grams == 0 { grams = product.packageGrams > 0 ? product.packageGrams : 100 }
        }
        EstimateNote(text: "Eklemeden önce ürünü ve değerleri paketinle karşılaştır.")
        PrimaryButton(title: "Doğru, güne ekle", systemImage: "checkmark") {
            context.insert(MealEntry(items: [item]))
            // Saving for next time is a convenience; a failure must not lose the meal.
            if !product.productId.isEmpty {
                let client = analysis
                let id = product.productId
                Task { try? await client.confirmProduct(id) }
            }
            dismiss()
        }
    }
}
