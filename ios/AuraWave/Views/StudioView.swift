import SwiftUI

struct StudioView: View {
    @EnvironmentObject var audio: AuraAudioManager

    private var band: BrainwaveBand { BrainwaveBand.forBeat(audio.beatHz) }
    private var halfBeat: Double { audio.waveMode == .binaural ? audio.beatHz / 2.0 : 0.0 }
    private var leftHz: Double { max(40.0, audio.carrierHz - halfBeat) }
    private var rightHz: Double { max(40.0, audio.carrierHz + halfBeat) }

    private let beatQuickPills: [(String, Double)] = [
        ("Delta 2Hz", 2), ("Theta 6Hz", 6), ("Alpha 10Hz", 10), ("Beta 18Hz", 18), ("Gamma 40Hz", 40)
    ]
    private let carrierQuickPills: [(String, Double)] = [
        ("136 Hz Om", 136), ("174 Hz Deep", 174), ("200 Hz Smooth", 200), ("432 Hz Warm", 432), ("528 Hz Clear", 528)
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                // Orb Visualizer Card
                VStack(spacing: 10) {
                    HarmonicOrbView(
                        primary: band.primaryColor,
                        secondary: band.secondaryColor,
                        isPlaying: audio.isPlaying && audio.sessionKind == .studio,
                        batterySaver: audio.batterySaver
                    )

                    Text("\(band.name) · \(String(format: "%.1f", audio.beatHz)) Hz")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(band.primaryColor.opacity(0.22))
                        .foregroundColor(.white)
                        .clipShape(Capsule())

                    Text("\(String(format: "%.1f", leftHz)) Hz L  •  \(String(format: "%.1f", rightHz)) Hz R")
                        .font(.headline.monospacedDigit())
                        .foregroundColor(.white)

                    Text(band.benefit)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)

                    HStack(spacing: 10) {
                        Button {
                            if audio.isPlaying && audio.sessionKind == .studio {
                                audio.pauseAll()
                            } else {
                                audio.playStudioWave()
                            }
                        } label: {
                            Label(
                                (audio.isPlaying && audio.sessionKind == .studio) ? "Pause Wave" : "Play Custom Wave",
                                systemImage: (audio.isPlaying && audio.sessionKind == .studio) ? "pause.fill" : "play.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(Color.white)
                            .clipShape(Capsule())
                        }

                        Button {
                            audio.saveCustomPreset()
                        } label: {
                            Text("Save Preset")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .glassCard()

                // Wave Mode Picker
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Wave Mode")
                                .font(.subheadline.bold())
                            Text(audio.waveMode == .binaural ? "Stereo L/R difference (headphones best)" : "Isochronic pulse (works on iPhone speakers)")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }
                        Spacer()
                        Picker("Wave Mode", selection: $audio.waveMode) {
                            ForEach(WaveMode.allCases, id: \.self) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                    }
                }
                .padding(16)
                .glassCard()

                // Sliders Card
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Brainwave Beat Frequency")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(String(format: "%.1f", audio.beatHz)) Hz")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundColor(.cyan)
                        }
                        Slider(value: $audio.beatHz, in: 0.5...50.0, step: 0.5)
                            .tint(.cyan)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(beatQuickPills, id: \.0) { label, val in
                                    Button(label) { audio.beatHz = val }
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(abs(audio.beatHz - val) < 0.2 ? Color.cyan.opacity(0.3) : Color.white.opacity(0.08))
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    Divider().background(Color.white.opacity(0.1))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Base Carrier Tone")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int(audio.carrierHz)) Hz")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundColor(.cyan)
                        }
                        Slider(value: $audio.carrierHz, in: 90...528, step: 1)
                            .tint(.cyan)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(carrierQuickPills, id: \.0) { label, val in
                                    Button(label) { audio.carrierHz = val }
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(abs(audio.carrierHz - val) < 1 ? Color.cyan.opacity(0.3) : Color.white.opacity(0.08))
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    Divider().background(Color.white.opacity(0.1))

                    Toggle(isOn: $audio.warmthEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Harmonic Warmth")
                                .font(.subheadline.weight(.semibold))
                            Text("Adds gentle octave shimmer for ear comfort")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }
                    }
                    .tint(.green)
                }
                .padding(16)
                .glassCard()

                // Ambient Soundscapes Mixer
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ambient Soundscapes")
                                .font(.subheadline.bold())
                            Text("Blend soothing nature & noise textures")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }
                        Spacer()
                        Text("\(Int(audio.ambientLevel * 100))%")
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundColor(.cyan)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(AmbientType.allCases) { amb in
                            Button {
                                audio.ambientType = amb
                                if amb != .none && !audio.isPlaying {
                                    audio.playStudioWave()
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: amb.systemIcon)
                                        .font(.title3)
                                    Text(amb.label)
                                        .font(.caption2.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(audio.ambientType == amb ? Color.cyan.opacity(0.24) : Color.white.opacity(0.06))
                                .foregroundColor(audio.ambientType == amb ? .white : .white.opacity(0.75))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(audio.ambientType == amb ? Color.cyan.opacity(0.65) : Color.white.opacity(0.12), lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        }
                    }

                    Slider(value: $audio.ambientLevel, in: 0...1)
                        .tint(.cyan)
                }
                .padding(16)
                .glassCard()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
    }
}
