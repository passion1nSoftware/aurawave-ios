import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var audio: AuraAudioManager
    @State private var searchText: String = ""
    @State private var selectedFilter: String = "all"
    @State private var showImporter: Bool = false

    private let filters: [(id: String, label: String)] = [
        ("all", "All Tracks"),
        ("mozart", "Mozart K.448"),
        ("spatial", "Spatial & Healing"),
        ("imported", "My Imports"),
        ("favorites", "Favorites")
    ]

    private let layerPresets: [(String, Double)] = [
        ("+ 40Hz Gamma", 40),
        ("+ 10Hz Alpha", 10),
        ("+ 6Hz Theta", 6),
        ("+ 2.5Hz Delta", 2.5)
    ]

    private var filteredBuiltIn: [BuiltInTrack] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return AuraCatalog.builtInTracks.filter { t in
            if selectedFilter == "mozart" && t.category != "mozart" { return false }
            if selectedFilter == "spatial" && t.category != "spatial" { return false }
            if selectedFilter == "imported" { return false }
            if selectedFilter == "favorites" && !audio.favorites.contains(t.id) { return false }
            if !q.isEmpty && !t.title.lowercased().contains(q) && !t.artist.lowercased().contains(q) { return false }
            return true
        }
    }

    private var filteredImported: [ImportedTrack] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return audio.importedTracks.filter { t in
            if selectedFilter == "mozart" || selectedFilter == "spatial" { return false }
            if selectedFilter == "favorites" && !audio.favorites.contains(t.id) { return false }
            if !q.isEmpty && !t.title.lowercased().contains(q) && !t.artist.lowercased().contains(q) { return false }
            return true
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                // Mozart K.448 Spotlight
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.yellow.opacity(0.24))
                            .frame(width: 58, height: 58)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Color.yellow.opacity(0.45), lineWidth: 1)
                            )
                        Image(systemName: "pianokeys")
                            .font(.title2)
                            .foregroundColor(Color(red: 1.0, green: 0.91, blue: 0.65))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("BUILT-IN CLASSICAL")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.yellow.opacity(0.22))
                            .foregroundColor(Color(red: 1.0, green: 0.91, blue: 0.65))
                            .clipShape(Capsule())
                        Text("Mozart Sonata in D major, K.448")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                        Text("All 3 movements in Two-Piano stereo — works 100% offline & resumes where you stopped.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.68))
                    }
                }
                .padding(14)
                .glassCard()

                // Import + Search Row
                HStack(spacing: 10) {
                    Button {
                        showImporter = true
                    } label: {
                        Label("Import", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(Color.white)
                            .clipShape(Capsule())
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.white.opacity(0.5))
                        TextField("Search Mozart, tracks...", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Capsule())
                }

                // Layer Binaural Wave with Music
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: $audio.layerWaveWithMusic) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Layer Binaural Wave with Music")
                                .font(.subheadline.weight(.semibold))
                            Text(audio.layerWaveWithMusic ? "Active: \(String(format: "%.1f", audio.layerBeatHz)) Hz wave beneath music" : "Off — playing music cleanly")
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
                            ForEach(layerPresets, id: \.0) { label, hz in
                                Button(label) {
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

                // Filter Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filters, id: \.id) { f in
                            Button(f.label) { selectedFilter = f.id }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(selectedFilter == f.id ? Color.white : Color.white.opacity(0.08))
                                .foregroundColor(selectedFilter == f.id ? .black : .white.opacity(0.78))
                                .clipShape(Capsule())
                        }
                    }
                }

                // Track Rows
                if filteredBuiltIn.isEmpty && filteredImported.isEmpty {
                    Text("No tracks match this filter. Tap Import to add MP3, M4A, or WAV files from iPhone Files.")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .glassCard()
                } else {
                    ForEach(filteredBuiltIn) { track in
                        let isCur = audio.isPlaying && audio.activeMusicId == track.id
                        let isFav = audio.favorites.contains(track.id)
                        HStack(spacing: 12) {
                            Button {
                                audio.playBuiltInTrack(track)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: track.iconName)
                                        .font(.title3)
                                        .foregroundColor(.yellow)
                                        .frame(width: 44, height: 44)
                                        .background(Color.white.opacity(0.09))
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text("\(track.artist) · \(track.durationLabel)")
                                            .font(.caption)
                                            .foregroundColor(.white.opacity(0.65))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                audio.toggleFavorite(track.id)
                            } label: {
                                Image(systemName: isFav ? "heart.fill" : "heart")
                                    .foregroundColor(isFav ? .pink : .white.opacity(0.6))
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .glassCard(isActive: isCur, accent: .yellow)
                    }

                    ForEach(filteredImported) { track in
                        let isCur = audio.isPlaying && audio.activeMusicId == track.id
                        let isFav = audio.favorites.contains(track.id)
                        let resume = audio.savedResumeText(for: track.id)
                        HStack(spacing: 12) {
                            Button {
                                audio.playImportedTrack(track)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "music.note")
                                        .font(.title3)
                                        .foregroundColor(.cyan)
                                        .frame(width: 44, height: 44)
                                        .background(Color.white.opacity(0.09))
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text("\(track.durationLabel)\(resume != nil ? " · \(resume!)" : "")")
                                            .font(.caption)
                                            .foregroundColor(resume != nil ? .cyan : .white.opacity(0.65))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                audio.toggleFavorite(track.id)
                            } label: {
                                Image(systemName: isFav ? "heart.fill" : "heart")
                                    .foregroundColor(isFav ? .pink : .white.opacity(0.6))
                                    .padding(6)
                            }
                            .buttonStyle(.plain)

                            Button {
                                audio.deleteImportedTrack(track)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.red.opacity(0.75))
                                    .padding(4)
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
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                audio.importAudioFiles(urls: urls)
            }
        }
    }
}
