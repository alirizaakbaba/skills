import LumenCore
import SwiftData
import SwiftUI

struct BodyScanView: View {
    let profile: UserProfile
    let openProgram: () -> Void

    @Query(sort: \WeightEntry.date, order: .reverse) private var weights: [WeightEntry]
    @Environment(\.analysis) private var analysis
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScanFlow(title: "Vücut taraması",
                 guidance: "Dar spor kıyafetiyle, kollar gövdeden biraz açık, baştan dizlere görün.",
                 camera: .back, countdown: 10) { photo -> StoredBodyScan in
            guard let weight = weights.first?.kg else { throw ScanProblem(message: "Önce kilonu ekle.") }
            let proportions = try await OnDeviceVision.measureBody(in: photo)
            let request = BodyRequest(image: try ImagePreparation.base64JPEG(photo),
                                      profile: profile.bodyProfile(weightKg: weight))
            let result = try await analysis.body(request)
            guard result.usable else { throw ScanProblem(message: result.rejectionReason) }
            let scan = StoredBodyScan(result: result, proportions: proportions)
            context.insert(ScanRecord(kind: .body, payload: try JSONEncoder().encode(scan)))
            return scan
        } result: { $scan in
            BodyResultContent(scan: scan)
            PrimaryButton(title: "Programıma geç", systemImage: "figure.run") {
                openProgram()
                dismiss()
            }
        }
    }
}

struct BodyResultContent: View {
    let scan: StoredBodyScan

    var body: some View {
        let result = scan.result
        Card("Tahmini yağ oranı") {
            Text("%\(result.bodyFatLow.whole) – %\(result.bodyFatHigh.whole)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
            Text(result.confidence.title).font(.subheadline).foregroundStyle(.secondary)
            Text(result.summary)
        }
        Card("Vücut oranları") {
            if let proportions = scan.proportions {
                LabeledContent("Omuz / bel", value: proportions.shoulderToWaist.formatted(.number.precision(.fractionLength(2))))
                LabeledContent("Bel / kalça", value: proportions.waistToHip.formatted(.number.precision(.fractionLength(2))))
                Text("Telefonunda, fotoğraftaki siluetten ölçüldü. Duruş ve kıyafet sonucu etkiler.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Bu fotoğraftan güvenilir ölçüm yapılamadı. Kollarını gövdenden açıp sade bir arka plan önünde tekrar dene.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Text(result.proportionNotes)
        }
        if !result.focusAreas.isEmpty {
            Card("Gelişime açık bölgeler") {
                ForEach(result.focusAreas) { focus in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(focus.area.title).fontWeight(.semibold)
                        Text(focus.reason).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
        EstimateNote(text: "Yağ oranı fotoğraftan yapılan bir yapay zekâ tahminidir; ölçüm cihazının yerini tutmaz.")
    }
}
