import SwiftUI

enum WaveMode: String, CaseIterable, Codable {
    case binaural = "Binaural"
    case isochronic = "Isochronic"
}

enum AmbientType: String, CaseIterable, Codable, Identifiable {
    case none = "none"
    case rain = "rain"
    case ocean = "ocean"
    case pink = "pink"
    case brown = "brown"
    case pad = "pad"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Off"
        case .rain: return "Warm Rain"
        case .ocean: return "Ocean Surf"
        case .pink: return "Pink Noise"
        case .brown: return "Brown Noise"
        case .pad: return "Space Pad"
        }
    }

    var systemIcon: String {
        switch self {
        case .none: return "nosign"
        case .rain: return "cloud.rain.fill"
        case .ocean: return "water.waves"
        case .pink: return "sparkles"
        case .brown: return "leaf.fill"
        case .pad: return "waveform.circle.fill"
        }
    }
}

struct BrainwaveBand {
    let name: String
    let minHz: Double
    let maxHz: Double
    let benefit: String
    let primaryColor: Color
    let secondaryColor: Color

    static let all: [BrainwaveBand] = [
        BrainwaveBand(name: "DELTA", minHz: 0.5, maxHz: 4.0,
                      benefit: "Deep restorative sleep, physical recovery & subconscious calm",
                      primaryColor: Color(red: 0.55, green: 0.36, blue: 0.96),
                      secondaryColor: Color(red: 0.39, green: 0.40, blue: 0.95)),
        BrainwaveBand(name: "THETA", minHz: 4.0, maxHz: 8.0,
                      benefit: "Deep meditation, vivid creativity, daydreaming & emotional reset",
                      primaryColor: Color(red: 0.08, green: 0.72, blue: 0.65),
                      secondaryColor: Color(red: 0.02, green: 0.71, blue: 0.83)),
        BrainwaveBand(name: "ALPHA", minHz: 8.0, maxHz: 13.0,
                      benefit: "Calm alertness, accelerated learning, reading & stress relief",
                      primaryColor: Color(red: 0.22, green: 0.74, blue: 0.97),
                      secondaryColor: Color(red: 0.39, green: 0.40, blue: 0.95)),
        BrainwaveBand(name: "BETA", minHz: 13.0, maxHz: 30.0,
                      benefit: "Sharp concentration, analytical problem-solving & sustained focus",
                      primaryColor: Color(red: 0.96, green: 0.62, blue: 0.04),
                      secondaryColor: Color(red: 0.23, green: 0.51, blue: 0.96)),
        BrainwaveBand(name: "GAMMA", minHz: 30.0, maxHz: 50.0,
                      benefit: "Peak cognitive binding, working memory recall & rapid insight",
                      primaryColor: Color(red: 0.93, green: 0.28, blue: 0.60),
                      secondaryColor: Color(red: 0.55, green: 0.36, blue: 0.96))
    ]

    static func forBeat(_ hz: Double) -> BrainwaveBand {
        for b in all where hz >= b.minHz && hz <= b.maxHz {
            return b
        }
        return hz < 0.5 ? all[0] : all[4]
    }
}

struct WavePreset: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let category: String
    let tags: [String]
    let band: String
    let carrierHz: Double
    let beatHz: Double
    let ambient: AmbientType
    let ambientVol: Double
    let musicId: String?
    let desc: String
}

struct BuiltInTrack: Identifiable {
    let id: String
    let title: String
    let artist: String
    let category: String
    let durationLabel: String
    let iconName: String
    let suggestedBeatHz: Double
}

struct ImportedTrack: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let artist: String
    let fileName: String
    let duration: Double
    let addedAt: Double

    var durationLabel: String {
        guard duration > 0, duration.isFinite else { return "Local Audio" }
        let m = Int(duration) / 60
        let s = Int(duration) % 60
        return String(format: "%d:%02d", m, s)
    }
}

struct OnlineTrack: Identifiable, Codable, Equatable {
    let id: String
    let identifier: String
    let title: String
    let artist: String
    let durationLabel: String
    let streamURL: String
    let fallbackURL: String?
    let artworkURL: String?
}

enum AuraCatalog {
    static let onlineQuickTags: [(label: String, query: String)] = [
        ("Mozart K.448", "Mozart Sonata K448"),
        ("Classical Piano", "classical piano solo"),
        ("Lo-Fi Study", "lofi chill study beats"),
        ("Ambient Focus", "ambient electronic focus"),
        ("Rain & Nature", "rain nature soundscape")
    ]
    static let categories: [(id: String, label: String)] = [
        ("all", "All"),
        ("focus", "Focus"),
        ("learning", "Learning"),
        ("memory", "Memory"),
        ("relaxation", "Relaxation"),
        ("meditation", "Meditation"),
        ("sleep", "Sleep"),
        ("favorites", "Favorites")
    ]

    static let presets: [WavePreset] = [
        WavePreset(id: "mozart-gamma-study", name: "Mozart K.448 + 40Hz Gamma", category: "focus",
                   tags: ["focus", "learning", "memory"], band: "GAMMA + MOZART",
                   carrierHz: 200, beatHz: 40, ambient: .none, ambientVol: 0.25, musicId: "mozart-k448-1",
                   desc: "Two-piano Mozart Sonata K.448 layered with 40 Hz Gamma for deep study and recall."),
        WavePreset(id: "laser-beta-focus", name: "Laser Focus", category: "focus",
                   tags: ["focus"], band: "BETA · 18 Hz",
                   carrierHz: 220, beatHz: 18, ambient: .pink, ambientVol: 0.22, musicId: nil,
                   desc: "Crisp 18 Hz Beta wave with gentle pink noise masking for distraction-free deep work."),
        WavePreset(id: "smr-flow", name: "Steady Study Flow", category: "focus",
                   tags: ["focus", "learning"], band: "LOW BETA · 14 Hz",
                   carrierHz: 190, beatHz: 14, ambient: .rain, ambientVol: 0.30, musicId: nil,
                   desc: "Sensorimotor Rhythm (14 Hz) for calm, sustained attention without mental jitter."),
        WavePreset(id: "cognitive-ignition", name: "40 Hz Cognitive Ignition", category: "focus",
                   tags: ["focus", "memory"], band: "GAMMA · 40 Hz",
                   carrierHz: 240, beatHz: 40, ambient: .pad, ambientVol: 0.24, musicId: nil,
                   desc: "Pure 40 Hz Gamma oscillation paired with a soft celestial pad for executive clarity."),
        WavePreset(id: "accelerated-learning", name: "Accelerated Learning", category: "learning",
                   tags: ["learning", "focus"], band: "ALPHA · 10 Hz",
                   carrierHz: 200, beatHz: 10, ambient: .rain, ambientVol: 0.28, musicId: nil,
                   desc: "Classic 10 Hz Alpha bridge that opens relaxed absorption while reading or studying."),
        WavePreset(id: "mozart-alpha-spatial", name: "Mozart Effect Spatial Boost", category: "learning",
                   tags: ["learning", "memory", "relaxation"], band: "ALPHA + MOZART",
                   carrierHz: 192, beatHz: 10, ambient: .none, ambientVol: 0.20, musicId: "mozart-k448-2",
                   desc: "Mozart K.448 Movement II (Andante) gently paired with 10 Hz Alpha harmony."),
        WavePreset(id: "language-coding", name: "Reading & Comprehension", category: "learning",
                   tags: ["learning"], band: "HIGH ALPHA · 12 Hz",
                   carrierHz: 210, beatHz: 12, ambient: .brown, ambientVol: 0.25, musicId: nil,
                   desc: "12 Hz High Alpha + warm brown noise to silence room chatter and absorb complex material."),
        WavePreset(id: "memory-consolidation", name: "Memory Consolidation", category: "memory",
                   tags: ["memory", "learning"], band: "GAMMA · 38 Hz",
                   carrierHz: 216, beatHz: 38, ambient: .none, ambientVol: 0.20, musicId: nil,
                   desc: "High-frequency Gamma synchrony designed to support encoding and active recall."),
        WavePreset(id: "recall-theta-alpha", name: "Recall Bridge (7.83 Hz)", category: "memory",
                   tags: ["memory", "meditation"], band: "SCHUMANN · 7.8 Hz",
                   carrierHz: 174, beatHz: 7.8, ambient: .pad, ambientVol: 0.28, musicId: nil,
                   desc: "Earth Schumann resonance (7.83 Hz) bridging Alpha and Theta for associative memory."),
        WavePreset(id: "mozart-allegro-memory", name: "Mozart K.448 Finale Clarity", category: "memory",
                   tags: ["memory", "focus"], band: "BETA + MOZART",
                   carrierHz: 200, beatHz: 16, ambient: .none, ambientVol: 0.20, musicId: "mozart-k448-3",
                   desc: "Energetic Movement III (Molto allegro) with 16 Hz Beta alertness for exam prep."),
        WavePreset(id: "calm-unwind", name: "Evening Calm Unwind", category: "relaxation",
                   tags: ["relaxation"], band: "ALPHA · 9 Hz",
                   carrierHz: 180, beatHz: 9, ambient: .ocean, ambientVol: 0.36, musicId: nil,
                   desc: "Soothing 9 Hz Alpha waves blended with rolling ocean surf to melt away tension."),
        WavePreset(id: "solfeggio-528-peace", name: "528 Hz Heart Peace", category: "relaxation",
                   tags: ["relaxation", "meditation"], band: "ALPHA · 8 Hz",
                   carrierHz: 528, beatHz: 8, ambient: .pad, ambientVol: 0.30, musicId: nil,
                   desc: "528 Hz warm carrier tone with 8 Hz Alpha for gentle emotional balance and release."),
        WavePreset(id: "432-celestial-rest", name: "432 Hz Celestial Drift", category: "relaxation",
                   tags: ["relaxation", "meditation"], band: "THETA · 6.5 Hz",
                   carrierHz: 432, beatHz: 6.5, ambient: .rain, ambientVol: 0.30, musicId: nil,
                   desc: "432 Hz harmonic resonance layered with soft rain for restorative afternoon calm."),
        WavePreset(id: "zen-meditation", name: "Zen Stillness", category: "meditation",
                   tags: ["meditation", "relaxation"], band: "THETA · 6 Hz",
                   carrierHz: 136, beatHz: 6, ambient: .pad, ambientVol: 0.25, musicId: nil,
                   desc: "136.1 Hz Om-inspired carrier with 6 Hz Theta waves for breathwork and mindfulness."),
        WavePreset(id: "lucid-visualization", name: "Deep Theta Insight", category: "meditation",
                   tags: ["meditation"], band: "THETA · 4.5 Hz",
                   carrierHz: 144, beatHz: 4.5, ambient: .ocean, ambientVol: 0.26, musicId: nil,
                   desc: "Borderline Theta state ideal for deep contemplation, creative visualization, and calm."),
        WavePreset(id: "gentle-sleep-descent", name: "Gentle Sleep Descent", category: "sleep",
                   tags: ["sleep", "relaxation"], band: "DELTA · 3 Hz",
                   carrierHz: 120, beatHz: 3, ambient: .rain, ambientVol: 0.38, musicId: nil,
                   desc: "Warm low-pitch 3 Hz Delta waves with cozy rain to quiet racing thoughts at bedtime."),
        WavePreset(id: "deep-restorative-delta", name: "Deep Dreamless Delta", category: "sleep",
                   tags: ["sleep"], band: "DELTA · 1.5 Hz",
                   carrierHz: 110, beatHz: 1.5, ambient: .brown, ambientVol: 0.40, musicId: nil,
                   desc: "Ultra-deep 1.5 Hz Delta with plush brown noise for uninterrupted overnight rest.")
    ]

    static let builtInTracks: [BuiltInTrack] = [
        BuiltInTrack(id: "mozart-k448-1", title: "Sonata in D major, K.448 — I. Allegro con spirito",
                     artist: "W.A. Mozart · Two-Piano Synthesis", category: "mozart",
                     durationLabel: "Looping Concert", iconName: "pianokeys", suggestedBeatHz: 40),
        BuiltInTrack(id: "mozart-k448-2", title: "Sonata in D major, K.448 — II. Andante",
                     artist: "W.A. Mozart · Two-Piano Synthesis", category: "mozart",
                     durationLabel: "Looping Concert", iconName: "music.quarternote.3", suggestedBeatHz: 10),
        BuiltInTrack(id: "mozart-k448-3", title: "Sonata in D major, K.448 — III. Molto allegro",
                     artist: "W.A. Mozart · Two-Piano Synthesis", category: "mozart",
                     durationLabel: "Looping Concert", iconName: "sparkles", suggestedBeatHz: 16),
        BuiltInTrack(id: "spatial-432-glass", title: "432 Hz Liquid Glass Resonance",
                     artist: "AuraWave Spatial Ensemble", category: "spatial",
                     durationLabel: "Generative ∞", iconName: "diamond.fill", suggestedBeatHz: 8),
        BuiltInTrack(id: "spatial-528-bells", title: "528 Hz Clarity Chimes & Pad",
                     artist: "AuraWave Spatial Ensemble", category: "spatial",
                     durationLabel: "Generative ∞", iconName: "bell.fill", suggestedBeatHz: 6)
    ]
}
