import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject var audio: AuraAudioManager
    var onSearchOnline: (String) -> Void = { _ in }

    @State private var searchText: String = ""
    @State private var selectedCategory: String = "all"
    @State private var showAllSessions: Bool = false

    private let quickMoodPills: [(label: String, presetId: String)] = [
        ("Focus 40Hz", "cognitive-ignition"),
        ("Alpha 10Hz", "accelerated-learning"),
        ("Theta 6Hz", "zen-meditation"),
        ("Delta 2Hz", "gentle-sleep-descent")
    ]

    private let mindCards: [(id: String, title: String, sub: String, icon: String, tint: Color)] = [
        ("cognitive-ignition", "Deep Focus", "40 Hz Gamma", "bolt.fill", .orange),
        ("accelerated-learning", "Calm Alpha", "10 Hz Learn", "waveform.path", .cyan),
        ("gentle-sleep-descent", "Sleep Delta", "3 Hz Rest", "moon.stars.fill", .purple),
        ("solfeggio-528-peace", "528 Hz Peace", "8 Hz Calm", "sparkles", .teal),
        ("mozart-alpha-spatial", "Mozart Andante", "10 Hz + K.448", "pianokeys", .yellow),
        ("zen-meditation", "Zen Stillness", "6 Hz Theta", "leaf.fill", .blue)
    ]

    private var filteredPresets: [WavePreset] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return audio.allPresets().filter { p in
            if !q.isEmpty {
                let hay = "\(p.name) \(p.desc) \(p.band) \(p.category)".lowercased()
                if !hay.contains(q) { return false }
            }
            if selectedCategory == "all" { return true }
            if selectedCategory == "favorites" { return audio.favorites.contains(p.id) }
            return p.category == selectedCategory || p.tags.contains(selectedCategory)
        }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                // Global Search Bar + 1-Tap Online Music Search
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.white.opacity(0.5))
                        TextField("Search waves, Mozart, or songs...", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                            .submitLabel(.search)
                            .onSubmit {
                                let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !q.isEmpty && filteredPresets.isEmpty {
                                    onSearchOnline(q)
                                }
                            }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Capsule())

                    let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        Button("Online →") {
                            onSearchOnline(trimmed)
                        }
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(Color.cyan.opacity(0.28))
                        .overlay(Capsule().stroke(Color.cyan.opacity(0.5), lineWidth: 1))
                        .clipShape(Capsule())
                    }
                }

                // Concept 1 Airy Hero Card
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color(red: 0.08, green: 0.09, blue: 0.12))
                        .overlay(
                            RadialGradient(
                                colors: [Color.orange.opacity(0.26), Color.clear],
                                center: UnitPoint(x: 0.25, y: 0.65),
                                startRadius: 10,
                                endRadius: 180
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        )
                        .overlay(
                            RadialGradient(
                                colors: [Color.cyan.opacity(0.24), Color.clear],
                                center: UnitPoint(x: 0.78, y: 0.55),
                                startRadius: 10,
                                endRadius: 180
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Mozart K.448 + 40 Hz")
                            .font(.title2.bold())
                            .foregroundColor(.white)

                        Text("Focus & Memory")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.68))

                        Button {
                            if let hero = AuraCatalog.presets.first {
                                audio.playPreset(hero)
                            }
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 22)
                                .padding(.vertical, 10)
                                .background(Color.white)
                                .clipShape(Capsule())
                        }
                        .padding(.top, 12)
                    }
                    .padding(24)
                }

                // Concept 3 Clean Rounded Pill Buttons
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(quickMoodPills, id: \.presetId) { item in
                            let isActive = audio.isPlaying && audio.activePresetId == item.presetId
                            Button {
                                if let preset = audio.allPresets().first(where: { $0.id == item.presetId }) {
                                    audio.playPreset(preset)
                                }
                            } label: {
                                Text(item.label)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 10)
                                    .background(isActive ? Color.white : Color.white.opacity(0.07))
                                    .foregroundColor(isActive ? .black : .white.opacity(0.90))
                                    .overlay(
                                        Capsule().stroke(Color.white.opacity(isActive ? 0 : 0.16), lineWidth: 1)
                                    )
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                // Concept 1 Horizontal "For Your Mind" Square Carousel
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("For Your Mind")
                            .font(.headline)
                            .foregroundColor(.white)
                        Spacer()
                        Button(showAllSessions ? "Show Less" : "See All") {
                            showAllSessions.toggle()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.cyan)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(mindCards, id: \.id) { card in
                                let playingThis = audio.isPlaying && audio.activePresetId == card.id
                                Button {
                                    if let preset = audio.allPresets().first(where: { $0.id == card.id }) {
                                        audio.playPreset(preset)
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Image(systemName: card.icon)
                                            .font(.title3)
                                            .foregroundColor(card.tint)
                                            .frame(width: 46, height: 46)
                                            .background(card.tint.opacity(0.16))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                    .stroke(card.tint.opacity(0.32), lineWidth: 1)
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                                        Spacer()

                                        Text(card.title)
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                        if playingThis {
                                            Text("● Playing")
                                                .font(.caption2)
                                                .foregroundColor(.cyan)
                                                .padding(.top, 2)
                                        }
                                    }
                                    .padding(16)
                                    .frame(width: 152, height: 156, alignment: .topLeading)
                                    .background(
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .fill(Color(red: 0.08, green: 0.09, blue: 0.12))
                                            .overlay(
                                                RadialGradient(
                                                    colors: [card.tint.opacity(0.24), Color.clear],
                                                    center: UnitPoint(x: 0.45, y: 0.55),
                                                    startRadius: 8,
                                                    endRadius: 115
                                                )
                                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                            )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .stroke(playingThis ? card.tint.opacity(0.8) : Color.white.opacity(0.14), lineWidth: playingThis ? 1.5 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Expandable Full Session Browser (only shown on Search or "See All")
                if showAllSessions || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(AuraCatalog.categories, id: \.id) { cat in
                                    Button {
                                        selectedCategory = cat.id
                                    } label: {
                                        Text(cat.label)
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(selectedCategory == cat.id ? Color.white : Color.white.opacity(0.08))
                                            .foregroundColor(selectedCategory == cat.id ? .black : .white.opacity(0.78))
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }

                        HStack {
                            Text("All Sessions")
                                .font(.headline)
                                .foregroundColor(.white)
                            Spacer()
                            Text("\(filteredPresets.count) sessions")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.5))
                        }

                        if filteredPresets.isEmpty {
                            VStack(spacing: 10) {
                                Text("No matching local sessions.")
                                    .font(.subheadline)
                                    .foregroundColor(.white.opacity(0.65))
                                Button("Search \"\(searchText)\" in Online Music →") {
                                    onSearchOnline(searchText)
                                }
                                .font(.caption.bold())
                                .foregroundColor(.cyan)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(22)
                            .glassCard()
                        } else {
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(filteredPresets) { preset in
                                    let playingThis = audio.isPlaying && audio.activePresetId == preset.id
                                    let isFav = audio.favorites.contains(preset.id)
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text(preset.band)
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color.white.opacity(0.11))
                                                .clipShape(Capsule())
                                                .foregroundColor(.white.opacity(0.9))
                                            Spacer()
                                            Button {
                                                audio.toggleFavorite(preset.id)
                                            } label: {
                                                Image(systemName: isFav ? "heart.fill" : "heart")
                                                    .font(.caption)
                                                    .foregroundColor(isFav ? .pink : .white.opacity(0.6))
                                                    .padding(6)
                                                    .background(Color.white.opacity(0.08))
                                                    .clipShape(Circle())
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        Text(preset.name)
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(2)

                                        Text(preset.desc)
                                            .font(.caption2)
                                            .foregroundColor(.white.opacity(0.65))
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(2)

                                        Spacer(minLength: 4)

                                        HStack {
                                            Text("\(Int(preset.carrierHz)) Hz Base")
                                            Spacer()
                                            Text(playingThis ? "● Playing" : (preset.musicId != nil ? "🎹 + Wave" : "▶ Play"))
                                                .foregroundColor(playingThis ? .cyan : .white.opacity(0.6))
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(.white.opacity(0.5))
                                    }
                                    .padding(14)
                                    .frame(minHeight: 162, alignment: .topLeading)
                                    .glassCard(isActive: playingThis)
                                    .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                    .onTapGesture {
                                        audio.playPreset(preset)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 150)
        }
    }
}
