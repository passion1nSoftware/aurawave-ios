import SwiftUI

struct SafetyGuideView: View {
    @EnvironmentObject var audio: AuraAudioManager

    private let guides: [(String, Color, String)] = [
        ("Delta (0.5 – 4 Hz)", .purple, "Deep dreamless sleep, physical recovery & night-time calm."),
        ("Theta (4 – 8 Hz)", .teal, "Deep meditation, creativity, intuition & subconscious relaxation."),
        ("Alpha (8 – 13 Hz)", .cyan, "Relaxed focus, accelerated learning, calm reading & stress relief."),
        ("Beta (13 – 30 Hz)", .orange, "Active concentration, problem-solving, coding & analytical work."),
        ("Gamma (30 – 50 Hz)", .pink, "40 Hz peak memory recall, cognitive binding & high-clarity focus."),
        ("Mozart Sonata K.448", .yellow, "Classic research piece associated with spatial-temporal focus & calm study.")
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                // iPhone Hearing & Battery Card
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("iPhone Hearing & Battery")
                                .font(.headline)
                            Text("Built natively for iPhone X OLED & off-screen audio")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }
                        Spacer()
                        Text("NATIVE iOS")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.22))
                            .foregroundColor(.green)
                            .clipShape(Capsule())
                    }

                    Toggle(isOn: $audio.batterySaver) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("iPhone Battery Saver (OLED Lite)")
                                .font(.subheadline.weight(.semibold))
                            Text("Keeps orb static to save battery on iPhone X")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }
                    }
                    .tint(.green)

                    Toggle(isOn: $audio.limiterEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Soft Peak Limiter")
                                .font(.subheadline.weight(.semibold))
                            Text("Prevents sudden loudness spikes or harsh clicks")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }
                    }
                    .tint(.green)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Max Output Ceiling")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int(audio.safetyCap * 100))%")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundColor(.cyan)
                        }
                        Slider(value: $audio.safetyCap, in: 0.25...1.0)
                            .tint(.cyan)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("• Comfortable Volume: Keep iPhone volume around 40–60%.")
                        Text("• Off-Screen Playback: Uses Apple AVAudioSession (.playback) so waves, Mozart K.448, Library & Online audio keep playing when you lock your screen.")
                        Text("• Health Note: Never listen while driving. Consult a doctor before rhythmic audio if you have a seizure history.")
                    }
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
                }
                .padding(16)
                .glassCard()

                // Science Guide
                VStack(alignment: .leading, spacing: 12) {
                    Text("Brainwave & Mozart Guide")
                        .font(.headline)

                    ForEach(guides, id: \.0) { title, color, desc in
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(color)
                                .frame(width: 10, height: 10)
                                .padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title)
                                    .font(.subheadline.bold())
                                Text(desc)
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.68))
                            }
                        }
                    }
                }
                .padding(16)
                .glassCard()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
    }
}
