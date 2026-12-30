import AVFoundation
import PhotosUI
import SwiftUI

/// Takes a photo with the camera or picks one from the library.
struct CaptureView: View {
    let guidance: String
    /// Seconds of countdown, for photos the person cannot take by hand.
    var countdown = 0
    let onPhoto: (UIImage) -> Void

    @State private var camera: CameraController
    @State private var state = CameraState.starting
    @State private var pickedItem: PhotosPickerItem?
    @State private var remaining: Int?
    @State private var timer: Task<Void, Never>?
    @Environment(\.openURL) private var openURL

    private enum CameraState { case starting, ready, denied, unavailable }

    init(guidance: String, position: AVCaptureDevice.Position, countdown: Int = 0,
         onPhoto: @escaping (UIImage) -> Void) {
        self.guidance = guidance
        self.countdown = countdown
        self.onPhoto = onPhoto
        _camera = State(initialValue: CameraController(position: position))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch state {
            case .starting:
                ProgressView().tint(.white)
            case .ready:
                CameraPreview(session: camera.session).ignoresSafeArea()
            case .denied:
                ContentUnavailableView {
                    Label("Kamera izni kapalı", systemImage: "camera")
                } description: {
                    Text("Ayarlardan izin verebilir ya da galeriden bir fotoğraf seçebilirsin.")
                } actions: {
                    Button("Ayarları aç") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.glass)
                }
                .foregroundStyle(.white)
            case .unavailable:
                ContentUnavailableView("Kamera kullanılamıyor", systemImage: "camera",
                                       description: Text("Galeriden bir fotoğraf seçebilirsin."))
                    .foregroundStyle(.white)
            }

            if let remaining {
                Text("\(remaining)")
                    .font(.system(size: 120, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(countsDown: true))
            }
        }
        .safeAreaInset(edge: .bottom) { controls }
        .task {
            guard await CameraController.requestAccess() else {
                state = .denied
                return
            }
            camera.start { ready in
                Task { @MainActor in state = ready ? .ready : .unavailable }
            }
        }
        .onDisappear {
            timer?.cancel()
            camera.stop()
        }
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    onPhoto(image)
                }
                pickedItem = nil
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 16) {
            Text(guidance)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)

            GlassEffectContainer(spacing: 24) {
                HStack(spacing: 32) {
                    PhotosPicker(selection: $pickedItem, matching: .images) {
                        Image(systemName: "photo.on.rectangle").font(.title2).frame(width: 36, height: 36)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Galeriden seç")

                    Button(action: shutter) {
                        Image(systemName: remaining == nil ? "circle.inset.filled" : "xmark")
                            .font(.system(size: 44))
                            .frame(width: 56, height: 56)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .disabled(state != .ready)
                    .accessibilityLabel(remaining == nil ? "Fotoğraf çek" : "Geri sayımı iptal et")

                    Button(action: camera.flip) {
                        Image(systemName: "arrow.triangle.2.circlepath.camera").font(.title2).frame(width: 36, height: 36)
                    }
                    .buttonStyle(.glass)
                    .disabled(state != .ready)
                    .accessibilityLabel("Kamerayı çevir")
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.bottom, 12)
    }

    private func shutter() {
        if remaining != nil {
            timer?.cancel()
            remaining = nil
            return
        }
        timer = Task {
            var seconds = countdown
            while seconds > 0 {
                withAnimation { remaining = seconds }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                seconds -= 1
            }
            remaining = nil
            camera.capture { image in
                if let image { onPhoto(image) }
            }
        }
    }
}
