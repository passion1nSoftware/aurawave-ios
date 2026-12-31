import SwiftUI

enum AuraTab: String, CaseIterable {
    case discover = "Listen Now"
    case studio = "Studio"
    case library = "Library"
    case online = "Online"
    case safety = "Safety"

    var shortLabel: String {
        switch self {
        case .discover: return "Home"
        case .studio: return "Studio"
        case .library: return "Library"
        case .online: return "Online"
        case .safety: return "Safety"
        }
    }

    var icon: String {
        switch self {
        case .discover: return "house.fill"
        case .studio: return "waveform"
        case .library: return "music.note.list"
        case .online: return "globe"
        case .safety: return "shield.checkered"
        }
    }

    var subtitle: String {
        switch self {
        case .discover: return "AuraWave · Spatial & Mozart Studio"
        case .studio: return "Custom Frequency & Soundscape Mixer"
        case .library: return "Mozart K.448 & Your Offline Tracks"
        case .online: return "Ad-Free Focus, Classical & Lo-Fi Stream"
        case .safety: return "iPhone Audio Care & Brainwave Science"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var audio: AuraAudioManager
    @State private var selectedTab: AuraTab = .discover
    @State private var showNowPlaying = false
    @State private var showTimerSheet = false

    private var activeBand: BrainwaveBand {
        BrainwaveBand.forBeat(audio.beatHz)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            OLEDBackdrop(primary: activeBand.primaryColor, secondary: activeBand.secondaryColor)

            VStack(spacing: 0) {
                // Top Glass Header
                HStack {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(LinearGradient(colors: [.white, activeBand.primaryColor, activeBand.secondaryColor], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(selectedTab.rawValue)
                                .font(.title2.bold())
                                .foregroundColor(.white)
                            Text(selectedTab.subtitle)
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.65))
                        }
                    }
                    Spacer()

                    HStack(spacing: 8) {
                        Button {
                            selectedTab = .safety
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(audio.limiterEnabled ? Color.green : Color.orange)
                                    .frame(width: 7, height: 7)
                                Text(audio.limiterEnabled ? "Safe" : "Open")
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.10))
                            .clipShape(Capsule())
                        }

                        Button {
                            showTimerSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "timer")
                                    .font(.caption)
                                Text(audio.timerRemainingSeconds > 0 ? formatClock(audio.timerRemainingSeconds) : "Timer")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.10))
                            .clipShape(Capsule())
                        }
                    }
                    .foregroundColor(.white)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)

                // Active Tab View
                Group {
                    switch selectedTab {
                    case .discover:
                        DiscoverView { query in
                            audio.pendingOnlineSearch = query
                            selectedTab = .online
                        }
                    case .studio: StudioView()
                    case .library: LibraryView()
                    case .online: OnlineMusicView()
                    case .safety: SafetyGuideView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Floating Mini-Player + Tab Bar
            VStack(spacing: 8) {
                if audio.sessionKind != nil {
                    HStack(spacing: 12) {
                        Button {
                            showNowPlaying = true
                        } label: {
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(LinearGradient(colors: [.white, activeBand.primaryColor, activeBand.secondaryColor], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 36, height: 36)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(audio.nowPlayingTitle)
                                        .font(.caption.bold())
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(audio.nowPlayingSubtitle)
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.65))
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                        }

                        Button {
                            audio.togglePlayPause()
                        } label: {
                            Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                .font(.subheadline)
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Circle())
                        }

                        Button {
                            audio.stopCompletely()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.caption)
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Circle())
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassCard()
                    .padding(.horizontal, 14)
                }

                // Bottom Floating Pill Tab Bar (Concept 3 Style)
                HStack(spacing: 4) {
                    ForEach(AuraTab.allCases, id: \.self) { tab in
                        Button {
                            selectedTab = tab
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                Text(tab.shortLabel)
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(selectedTab == tab ? Color.white.opacity(0.16) : Color.clear)
                            .foregroundColor(selectedTab == tab ? .white : .white.opacity(0.62))
                            .clipShape(Capsule())
                        }
                    }
                }
                .padding(5)
                .frame(maxWidth: 360)
                .background(Color(red: 0.08, green: 0.09, blue: 0.14).opacity(0.94))
                .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))
                .clipShape(Capsule())
                .padding(.horizontal, 18)
                .padding(.bottom, 6)
            }

            // Toast Pill
            if let msg = audio.toastMessage {
                VStack {
                    Text(msg)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color(red: 0.12, green: 0.15, blue: 0.24).opacity(0.96))
                        .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                        .clipShape(Capsule())
                        .padding(.top, 56)
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showNowPlaying) {
            NowPlayingSheetView(showTimerSheet: $showTimerSheet)
                .environmentObject(audio)
        }
        .sheet(isPresented: $showTimerSheet) {
            SleepTimerSheetView()
                .environmentObject(audio)
                .presentationDetents([.medium])
        }
    }

    private func formatClock(_ sec: Int) -> String {
        String(format: "%d:%02d", sec / 60, sec % 60)
    }
}

struct NowPlayingSheetView: View {
    @EnvironmentObject var audio: AuraAudioManager
    @Environment(\.dismiss) var dismiss
    @Binding var showTimerSheet: Bool

    private var band: BrainwaveBand { BrainwaveBand.forBeat(audio.beatHz) }

    var body: some View {
        ZStack {
            OLEDBackdrop(primary: band.primaryColor, secondary: band.secondaryColor)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.down")
                                .font(.headline)
                                .frame(width: 38, height: 38)
                                .background(Color.white.opacity(0.1))
                                .clipShape(Circle())
                        }
                        Spacer()
                        Text("NOW PLAYING")
                            .font(.caption.bold())
                            .foregroundColor(.white.opacity(0.65))
                        Spacer()
                        if let favId = audio.activePresetId ?? audio.activeMusicId {
                            let isFav = audio.favorites.contains(favId)
                            Button { audio.toggleFavorite(favId) } label: {
                                Image(systemName: isFav ? "heart.fill" : "heart")
                                    .foregroundColor(isFav ? .pink : .white)
                                    .frame(width: 38, height: 38)
                                    .background(Color.white.opacity(0.1))
                                    .clipShape(Circle())
                            }
                        } else {
                            Spacer().frame(width: 38)
                        }
                    }

                    HarmonicOrbView(
                        primary: band.primaryColor,
                        secondary: band.secondaryColor,
                        isPlaying: audio.isPlaying,
                        batterySaver: audio.batterySaver
                    )

                    Text(audio.nowPlayingBadge)
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())

                    VStack(spacing: 4) {
                        Text(audio.nowPlayingTitle)
                            .font(.title3.bold())
                            .multilineTextAlignment(.center)
                        Text(audio.nowPlayingSubtitle)
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.68))
                    }

                    if audio.duration > 0 {
                        VStack(spacing: 4) {
                            Slider(
                                value: Binding(
                                    get: { audio.currentTime },
                                    set: { audio.seekFileTrack(to: $0) }
                                ),
                                in: 0...max(1, audio.duration)
                            )
                            .tint(.white)
                            HStack {
                                Text(formatTime(audio.currentTime))
                                Spacer()
                                Text(formatTime(audio.duration))
                            }
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.white.opacity(0.55))
                        }
                    }

                    HStack(spacing: 28) {
                        Button { audio.stepTrack(-1) } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.title2)
                                .frame(width: 48, height: 48)
                                .background(Color.white.opacity(0.1))
                                .clipShape(Circle())
                        }
                        Button { audio.togglePlayPause() } label: {
                            Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title)
                                .foregroundColor(.black)
                                .frame(width: 68, height: 68)
                                .background(Color.white)
                                .clipShape(Circle())
                        }
                        Button { audio.stepTrack(1) } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.title2)
                                .frame(width: 48, height: 48)
                                .background(Color.white.opacity(0.1))
                                .clipShape(Circle())
                        }
                    }

                    VStack(spacing: 12) {
                        mixerRow(title: "Binaural Wave Level", value: $audio.waveLevel)
                        mixerRow(title: "Music / Mozart Level", value: $audio.musicLevel)
                        mixerRow(title: "Ambient Layer", value: $audio.ambientLevel)
                    }
                    .padding(16)
                    .glassCard()

                    HStack(spacing: 12) {
                        Button {
                            audio.loopEnabled.toggle()
                        } label: {
                            Text("Loop: \(audio.loopEnabled ? "On" : "Off")")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Capsule())
                        }
                        Button {
                            dismiss()
                            showTimerSheet = true
                        } label: {
                            Text("Sleep Timer")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                }
                .foregroundColor(.white)
                .padding(20)
            }
        }
    }

    private func mixerRow(title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.semibold))
                Spacer()
                Text("\(Int(value.wrappedValue * 100))%").font(.caption.bold().monospacedDigit()).foregroundColor(.cyan)
            }
            Slider(value: value, in: 0...1).tint(.cyan)
        }
    }

    private func formatTime(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct SleepTimerSheetView: View {
    @EnvironmentObject var audio: AuraAudioManager
    @Environment(\.dismiss) var dismiss
    private let options = [0, 10, 20, 30, 45, 60, 90]

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.06, blue: 0.10).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Sleep & Session Timer")
                        .font(.headline)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.subheadline.bold())
                }
                Text(audio.timerRemainingSeconds > 0 ? "Fading out in \(audio.timerRemainingSeconds / 60):\(String(format: "%02d", audio.timerRemainingSeconds % 60))" : "Audio gently fades out over 15 seconds when the timer ends.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(options, id: \.self) { mins in
                        Button {
                            if mins == 0 { audio.clearSleepTimer() }
                            else { audio.startSleepTimer(minutes: mins) }
                            dismiss()
                        } label: {
                            Text(mins == 0 ? "Off" : "\(mins) min")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.white.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
                Spacer()
            }
            .foregroundColor(.white)
            .padding(20)
        }
    }
}
