import LumenCore
import SwiftData
import SwiftUI

struct FaceScanView: View {
    @Environment(\.analysis) private var analysis
    @Environment(\.modelContext) private var context

    var body: some View {
        ScanFlow(title: "Yüz taraması",
                 guidance: "Aydınlık bir yerde, düz bakarak çek. Gözlüğünü çıkar.",
                 camera: .front) { photo -> FaceResult in
            try await OnDeviceVision.checkFace(in: photo)
            let result = try await analysis.face(ImageRequest(image: ImagePreparation.base64JPEG(photo)))
            guard result.usable else { throw ScanProblem(message: result.rejectionReason) }
            context.insert(ScanRecord(kind: .face, payload: try JSONEncoder().encode(result)))
            return result
        } result: { $result in
            FaceResultContent(result: result)
        }
    }
}

struct FaceResultContent: View {
    let result: FaceResult

    var body: some View {
        if let overall = result.overallScore {
            Card {
                VStack(spacing: 12) {
                    ProgressRing(fraction: Double(overall) / 100) {
                        VStack {
                            Text("\(overall)").font(.system(size: 48, weight: .bold, design: .rounded))
                            Text("bakım puanı").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 160, height: 160)
                    .accessibilityElement(children: .combine)
                    Text(result.summary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
        }
        ForEach(result.regions) { item in
            Card {
                LabeledBar(title: item.region.title, value: "\(item.score)", fraction: Double(item.score) / 100)
                Text(item.observation).font(.subheadline)
                ForEach(item.advice, id: \.self) { advice in
                    Label(advice, systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        EstimateNote(text: "Yapay zekâ tahmini. Puanlar görünen bakım durumunu anlatır, güzellik ölçmez. Tıbbi değerlendirme değildir.")
    }
}
