import SwiftUI

/// Asks before any photo or body data leaves the device.
struct ConsentView: View {
    let onAccept: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Page {
                Card("Analiz nasıl yapılır?") {
                    Label("Fotoğrafın ve gerekli bilgilerin (yaş, cinsiyet, boy, kilo) şifreli bağlantıyla LUMEN sunucusuna gönderilir.",
                          systemImage: "lock")
                    Label("Analizi Anthropic şirketinin Claude yapay zekâsı yapar. Anthropic verileri sınırlı bir süre (30 güne kadar) saklayabilir.",
                          systemImage: "sparkles")
                    Label("LUMEN sunucusu fotoğraflarını saklamaz. Sonuçlar yalnızca bu telefonda tutulur. Onayladığın paketli ürünlerin adı ve besin değerleri, herkes için ortak ürün listesine eklenir.",
                          systemImage: "iphone")
                    Label("Sonuçlar tahmindir; tıbbi teşhis veya tavsiye değildir.", systemImage: "cross.case")
                }
                PrimaryButton(title: "Kabul ediyorum") {
                    dismiss()
                    onAccept()
                }
                Button("Şimdi değil") { dismiss() }
                    .buttonStyle(.glass)
            }
            .navigationTitle("Gizlilik")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

enum ConsentKey {
    static let analysis = "analysisConsent"
}
