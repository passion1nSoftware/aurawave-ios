import SwiftUI

struct OnlineMusicView: View {
    @EnvironmentObject var audio: AuraAudioManager
    @State private var searchQuery: String = ""
    @State private var selectedTag: String = "Mozart K.448"

    private let waveQuickPills: [(String, Double)] = [
        ("40Hz Gamma", 40), ("10Hz Alpha", 10), ("6Hz Theta", 6), ("2.5Hz Delta", 2.5)
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Spotify-Style Search Bar
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.white.opacity(0.5))
                        TextField("Search Mozart, piano, lofi, ambient...", text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                            .submitLabel(.search)
                            .onSubmit { runSearch() }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Capsule())

                    Button("Search") { runSearch() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.white)
                        .clipShape(Capsule())
                }

                // Quick Category Pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AuraCatalog.onlineQuickTags, id: \.label) { tag in
                            Button(tag.label) {
                                selectedTag = tag.label
                                searchQuery = tag.query
                                Task { await audio.searchOnlineCatalog(query: tag.query) }
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(selectedTag == tag.label ? Color.white : Color.white.opacity(0.08))
                            .foregroundColor(selectedTag == tag.label ? .black : .white.opacity(0.85))
                            .clipShape(Capsule())
                        }
                    }
                }

                // Layer Binaural Wave Strip
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $audio.layerWaveWithMusic) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Layer Binaural Wave Underneath")
                                .font(.subheadline.weight(.semibold))
                            Text(audio.layerWaveWithMusic ? "Active: \(String(format: "%.1f", audio.layerBeatHz)) Hz wave" : "Off — pure ad-free music")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }
                    }
                    .tint(.green)
                    .onChange(of: audio.layerWaveWithMusic) { _ in
                        audio.refreshMusicWaveLayer()
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(waveQuickPills, id: \.0) { label, hz in
                                Button("+ \(label)") {
                                    audio.layerBeatHz = hz
                                    audio.layerWaveWithMusic = true
                                    audio.refreshMusicWaveLayer()
                                    audio.showToast("Layered \(Int(hz)) Hz wave")
                                }
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background((audio.layerWaveWithMusic && audio.layerBeatHz == hz) ? Color.cyan.opacity(0.32) : Color.white.opacity(0.08))
                                .clipShape(Capsule())
                            }
                        }
                    }
                }
                .padding(14)
                .glassCard()

                // Results List
                if audio.isSearchingOnline {
                    HStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Searching ad-free audio catalog...")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .glassCard()
                } else if let err = audio.onlineError {
                    Text(err)
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .glassCard()
                } else if audio.onlineTracks.isEmpty {
                    Text("Search classical, Mozart, lo-fi, or ambient music above to play instantly without ads.")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .glassCard()
                } else {
                    ForEach(audio.onlineTracks) { track in
                        let isCur = audio.isPlaying && audio.activeMusicId == track.id
                        let isTrackBuffering = isCur && audio.isBufferingOnline
                        let isDownloading = audio.downloadingTrackIds.contains(track.id)
                        HStack(spacing: 12) {
                            Button {
                                audio.playOnlineTrack(track)
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        AsyncImage(url: URL(string: track.artworkURL ?? "")) { phase in
                                            if let img = phase.image {
                                                img.resizable().scaledToFill()
                                            } else {
                                                ZStack {
                                                    Color.white.opacity(0.08)
                                                    Image(systemName: "music.note")
                                                        .foregroundColor(.cyan)
                                                }
                                            }
                                        }
                                        if isTrackBuffering {
                                            Color.black.opacity(0.55)
                                            ProgressView()
                                                .tint(.cyan)
                                        }
                                    }
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text(isTrackBuffering ? "Buffering..." : "\(track.artist) · \(track.durationLabel)")
                                            .font(.caption)
                                            .foregroundColor(isCur ? .cyan : .white.opacity(0.65))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                Task { await audio.downloadOnlineTrack(track) }
                            } label: {
                                if isDownloading {
                                    ProgressView().tint(.cyan).frame(width: 30, height: 30)
                                } else {
                                    Image(systemName: "arrow.down.circle")
                                        .font(.title3)
                                        .foregroundColor(.white.opacity(0.78))
                                        .padding(4)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .glassCard(isActive: isCur, accent: .cyan)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .onAppear {
            if !applyPendingSearchIfNeeded() && audio.onlineTracks.isEmpty && !audio.isSearchingOnline {
                Task { await audio.searchOnlineCatalog(query: "Mozart Sonata K448") }
            }
        }
        .onChange(of: audio.pendingOnlineSearch) { _ in
            _ = applyPendingSearchIfNeeded()
        }
    }

    private func runSearch() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        selectedTag = ""
        Task { await audio.searchOnlineCatalog(query: q) }
    }

    @discardableResult
    private func applyPendingSearchIfNeeded() -> Bool {
        let q = audio.pendingOnlineSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return false }
        searchQuery = q
        selectedTag = ""
        audio.pendingOnlineSearch = ""
        Task { await audio.searchOnlineCatalog(query: q) }
        return true
    }
}
