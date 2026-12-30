import AVFoundation
import SwiftUI

/// The path every scan follows: take a photo, ask permission once, analyse, show the result or the problem.
struct ScanFlow<Output, ResultContent: View>: View {
    let title: String
    let guidance: String
    let camera: AVCaptureDevice.Position
    var countdown = 0
    let analyze: (UIImage) async throws -> Output
    @ViewBuilder let result: (Binding<Output>) -> ResultContent

    private enum Phase {
        case capture
        case analyzing(UIImage)
        case done(Output)
        case failed(String)
    }

    @State private var phase = Phase.capture
    @State private var waitingForConsent: UIImage?
    @State private var showingConsent = false
    @State private var work: Task<Void, Never>?
    @AppStorage(ConsentKey.analysis) private var consented = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Kapat", systemImage: "xmark") { dismiss() }
                    }
                }
        }
        .sheet(isPresented: $showingConsent) {
            ConsentView {
                consented = true
                if let photo = waitingForConsent { start(photo) }
            }
        }
        .onDisappear { work?.cancel() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .capture:
            CaptureView(guidance: guidance, position: camera, countdown: countdown) { photo in
                if consented {
                    start(photo)
                } else {
                    waitingForConsent = photo
                    showingConsent = true
                }
            }
        case .analyzing(let photo):
            AnalyzingView(photo: photo)
        case .done(let output):
            Page {
                result(Binding(
                    get: { if case .done(let value) = phase { value } else { output } },
                    set: { phase = .done($0) }))
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Analiz yapılamadı", systemImage: "exclamationmark.magnifyingglass")
            } description: {
                Text(message)
            } actions: {
                Button("Tekrar dene") { withAnimation { phase = .capture } }
                    .buttonStyle(.glassProminent)
            }
        }
    }

    private func start(_ photo: UIImage) {
        waitingForConsent = nil
        let prepared = ImagePreparation.prepared(photo)
        withAnimation(.smooth) { phase = .analyzing(prepared) }
        work = Task {
            do {
                let output = try await analyze(prepared)
                withAnimation(.smooth) { phase = .done(output) }
            } catch is CancellationError {
                return
            } catch {
                withAnimation(.smooth) { phase = .failed(userMessage(for: error)) }
            }
        }
    }
}

private struct AnalyzingView: View {
    let photo: UIImage

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Image(uiImage: photo)
                .resizable()
                .scaledToFit()
                .opacity(0.55)
            HStack(spacing: 12) {
                ProgressView()
                Text("Analiz ediliyor…").fontWeight(.medium)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .glassEffect(.regular, in: .capsule)
        }
    }
}
