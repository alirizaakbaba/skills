import SwiftUI

enum ScanType: String, Identifiable, CaseIterable {
    case face, body, food, product

    var id: String { rawValue }

    var title: String {
        switch self {
        case .face: "Yüz taraması"
        case .body: "Vücut taraması"
        case .food: "Yemek taraması"
        case .product: "Paketli ürün"
        }
    }

    var subtitle: String {
        switch self {
        case .face: "Bölge bölge bakım puanı ve öneriler"
        case .body: "Yağ oranı tahmini ve odak bölgeleri"
        case .food: "Kalori, protein, karbonhidrat ve yağ"
        case .product: "Paketi göster, değerlerini bulalım"
        }
    }

    var systemImage: String {
        switch self {
        case .face: "face.smiling"
        case .body: "figure.arms.open"
        case .food: "fork.knife"
        case .product: "shippingbox"
        }
    }
}

struct ScanHubView: View {
    let profile: UserProfile
    @Binding var tab: AppTab
    @State private var active: ScanType?
    @Namespace private var transition

    var body: some View {
        NavigationStack {
            Page {
                GlassEffectContainer(spacing: Theme.spacing) {
                    VStack(spacing: Theme.spacing) {
                        ForEach(ScanType.allCases) { type in
                            Button { active = type } label: { row(type) }
                                .buttonStyle(.plain)
                                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.cornerRadius))
                                .matchedTransitionSource(id: type, in: transition)
                        }
                    }
                }
            }
            .navigationTitle("Tara")
        }
        .fullScreenCover(item: $active) { type in
            destination(type)
                .navigationTransition(.zoom(sourceID: type, in: transition))
        }
    }

    private func row(_ type: ScanType) -> some View {
        HStack(spacing: 16) {
            Image(systemName: type.systemImage)
                .font(.largeTitle)
                .foregroundStyle(Theme.accent)
                .frame(width: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(type.title).font(.title3.weight(.semibold))
                Text(type.subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(24)
        .contentShape(.rect)
    }

    @ViewBuilder private func destination(_ type: ScanType) -> some View {
        switch type {
        case .face: FaceScanView()
        case .body: BodyScanView(profile: profile) { tab = .program }
        case .food: FoodScanView()
        case .product: ProductScanView()
        }
    }
}
