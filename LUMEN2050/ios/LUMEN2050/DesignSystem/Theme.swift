import SwiftUI

enum Theme {
    static let accent = Color("AccentColor")
    static let spacing: CGFloat = 16
    static let cornerRadius: CGFloat = 28
}

/// A soft background that gives Liquid Glass something to refract.
struct AmbientBackground: View {
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [Theme.accent.opacity(0.18), .clear, .teal.opacity(0.10)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .ignoresSafeArea()
    }
}

/// The scrolling page used by every screen.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.spacing) { content }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
        }
        .background(AmbientBackground())
    }
}

/// Content cards stay solid for legibility; glass is reserved for controls.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.headline)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.regularMaterial, in: .rect(cornerRadius: Theme.cornerRadius))
    }
}

struct PrimaryButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
    }
}

struct ProgressRing<Label: View>: View {
    let fraction: Double
    var lineWidth: CGFloat = 14
    @ViewBuilder var label: Label

    var body: some View {
        ZStack {
            Circle().stroke(Theme.accent.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(Theme.accent.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.8), value: fraction)
            label
        }
    }
}

struct LabeledBar: View {
    let title: String
    let value: String
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(value).foregroundStyle(.secondary).contentTransition(.numericText())
            }
            .font(.subheadline)
            ProgressView(value: min(max(fraction, 0), 1))
                .animation(.smooth, value: fraction)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Shown wherever a number comes from a model rather than a measurement.
struct EstimateNote: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

extension Double {
    var whole: String { formatted(.number.precision(.fractionLength(0))) }
    var oneDecimal: String { formatted(.number.precision(.fractionLength(1))) }
}
