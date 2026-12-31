import SwiftUI

struct GlassCardModifier: ViewModifier {
    var isActive: Bool = false
    var accent: Color = Color(red: 0.35, green: 0.78, blue: 0.98)

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.09),
                                Color(red: 0.06, green: 0.07, blue: 0.12).opacity(0.88)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(isActive ? accent.opacity(0.75) : Color.white.opacity(0.14), lineWidth: isActive ? 1.5 : 1)
            )
    }
}

extension View {
    func glassCard(isActive: Bool = false, accent: Color = Color(red: 0.35, green: 0.78, blue: 0.98)) -> some View {
        modifier(GlassCardModifier(isActive: isActive, accent: accent))
    }
}

struct OLEDBackdrop: View {
    let primary: Color
    let secondary: Color

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(
                colors: [primary.opacity(0.18), Color.clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 340
            )
            .ignoresSafeArea()
            RadialGradient(
                colors: [secondary.opacity(0.14), Color.clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 360
            )
            .ignoresSafeArea()
        }
    }
}

struct HarmonicOrbView: View {
    let primary: Color
    let secondary: Color
    let isPlaying: Bool
    let batterySaver: Bool

    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [primary.opacity(isPlaying ? 0.35 : 0.18), Color.clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 95
                    )
                )
                .frame(width: 190, height: 190)

            Circle()
                .stroke(primary.opacity(isPlaying ? 0.48 : 0.25), lineWidth: 1.5)
                .frame(width: 152, height: 152)
                .scaleEffect((!batterySaver && isPlaying && pulse) ? 1.06 : 1.0)

            Circle()
                .stroke(secondary.opacity(isPlaying ? 0.36 : 0.18), lineWidth: 1.2)
                .frame(width: 174, height: 174)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.75), primary.opacity(0.7), secondary.opacity(0.85)],
                        center: .topLeading,
                        startRadius: 8,
                        endRadius: 72
                    )
                )
                .frame(width: 118, height: 118)
                .overlay(
                    Circle().stroke(Color.white.opacity(0.38), lineWidth: 1.2)
                )
                .scaleEffect((!batterySaver && isPlaying && pulse) ? 1.04 : 1.0)
        }
        .onAppear { updateAnimation() }
        .onChange(of: isPlaying) { _ in updateAnimation() }
        .onChange(of: batterySaver) { _ in updateAnimation() }
    }

    private func updateAnimation() {
        if isPlaying && !batterySaver {
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                pulse = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                pulse = false
            }
        }
    }
}
