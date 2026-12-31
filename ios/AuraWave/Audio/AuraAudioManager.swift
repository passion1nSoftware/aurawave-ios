import AVFoundation
import Combine
import CoreMedia
import Foundation
import MediaPlayer
import SwiftUI
import os.lock

/// Real-time lock-protected synthesis parameters read on the CoreAudio render thread.
private final class SynthRenderState: @unchecked Sendable {
    var lock = os_unfair_lock_s()

    var waveActive: Bool = false
    var carrierHz: Double = 200.0
    var beatHz: Double = 10.0
    var isochronic: Bool = false
    var warmth: Bool = true
    var waveGain: Double = 0.55

    var ambientType: AmbientType = .none
    var ambientGain: Double = 0.35

    var safetyCap: Double = 0.75
    var limiterEnabled: Bool = true

    // Phase & filter accumulators (audio-thread only)
    var phaseL: Double = 0
    var phaseR: Double = 0
    var warmPhaseL: Double = 0
    var warmPhaseR: Double = 0
    var isoPhase: Double = 0
    var oceanLfoPhase: Double = 0
    var padPhases: [Double] = [0, 0, 0, 0]

    // Pink & Brown noise state
    var b0: Double = 0; var b1: Double = 0; var b2: Double = 0
    var b3: Double = 0; var b4: Double = 0; var b5: Double = 0; var b6: Double = 0
    var brownL: Double = 0; var brownR: Double = 0
    var rainLpL: Double = 0; var rainLpR: Double = 0
    var rngState: UInt64 = 0x123456789ABCDEF0

    // Sleep timer hardware fade
    var sleepFadeMultiplier: Double = 1.0

    @inline(__always)
    func nextWhite() -> Double {
        rngState = rngState &* 6364136223846793005 &+ 1442695040888963407
        let val = Double((rngState >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        return val * 2.0 - 1.0
    }
}

enum ActiveSessionKind: String {
    case preset
    case studio
    case music
    case online
}

@MainActor
final class AuraAudioManager: NSObject, ObservableObject {
    // MARK: - Published UI State
    @Published var isPlaying: Bool = false
    @Published var sessionKind: ActiveSessionKind? = nil
    @Published var activePresetId: String? = nil
    @Published var activeMusicId: String? = nil
    @Published var nowPlayingTitle: String = "Ready"
    @Published var nowPlayingSubtitle: String = "Tap any session to begin"
    @Published var nowPlayingBadge: String = "10 Hz"

    // Studio parameters
    @Published var carrierHz: Double = 200 { didSet { syncSynthParams() } }
    @Published var beatHz: Double = 10 { didSet { syncSynthParams() } }
    @Published var waveMode: WaveMode = .binaural { didSet { syncSynthParams() } }
    @Published var warmthEnabled: Bool = true { didSet { syncSynthParams(); saveSettings() } }
    @Published var ambientType: AmbientType = .none { didSet { syncSynthParams() } }

    // Mixer levels (0...1)
    @Published var waveLevel: Double = 0.55 { didSet { syncSynthParams(); saveSettings() } }
    @Published var musicLevel: Double = 0.75 { didSet { updateMusicVolume(); saveSettings() } }
    @Published var ambientLevel: Double = 0.35 { didSet { syncSynthParams(); saveSettings() } }

    // Safety & Battery
    @Published var safetyCap: Double = 0.75 { didSet { syncSynthParams(); updateMusicVolume(); saveSettings() } }
    @Published var limiterEnabled: Bool = true { didSet { syncSynthParams(); saveSettings() } }
    @Published var batterySaver: Bool = true { didSet { saveSettings() } }
    @Published var loopEnabled: Bool = true

    // Music Library & Layering
    @Published var layerWaveWithMusic: Bool = false
    @Published var layerBeatHz: Double = 40
    @Published var importedTracks: [ImportedTrack] = []
    @Published var favorites: Set<String> = []
    @Published var customPresets: [WavePreset] = []
    @Published var onlineBookmarks: [OnlineBookmark] = []
    @Published var pendingOnlineSearch: String = ""

    // Progress (for imported tracks)
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0

    // Sleep Timer
    @Published var timerRemainingSeconds: Int = 0
    @Published var toastMessage: String? = nil

    // MARK: - Audio Nodes & Players
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let scorePlayer = AVAudioPlayerNode()
    private let renderState = SynthRenderState()
    private let sampleRate: Double = 44100

    private var scoreBufferCache: [String: AVAudioPCMBuffer] = [:]
    private var activeScoreId: String? = nil
    private var scorePositions: [String: Double] = [:] // seconds
    private var scoreStartedAt: Date? = nil
    private var scoreBaseOffset: Double = 0
    private var scoreDuration: Double = 0

    private var filePlayer: AVAudioPlayer? = nil
    private var activeFileTrackId: String? = nil
    private var trackPositions: [String: Double] = [:] // seconds
    private var progressTimer: Timer? = nil
    private var sleepTimer: Timer? = nil
    private var sleepEndAt: Date? = nil
    private var toastTask: Task<Void, Never>? = nil

    // Persistence Keys
    private let kSettings = "aurawave_ios_settings_v1"
    private let kFavs = "aurawave_ios_favs_v1"
    private let kCustom = "aurawave_ios_custom_v1"
    private let kPositions = "aurawave_ios_positions_v1"
    private let kTracks = "aurawave_ios_tracks_v1"
    private let kBookmarks = "aurawave_ios_bookmarks_v1"

    override init() {
        super.init()
        loadPersistedState()
        configureAudioSession()
        setupAudioEngine()
        setupRemoteCommands()
        observeAudioNotifications()
    }

    // MARK: - Persistence
    private func loadPersistedState() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: kFavs), let arr = try? JSONDecoder().decode([String].self, from: data) {
            favorites = Set(arr)
        }
        if let data = ud.data(forKey: kCustom), let arr = try? JSONDecoder().decode([WavePreset].self, from: data) {
            customPresets = arr
        }
        if let data = ud.data(forKey: kPositions), let dict = try? JSONDecoder().decode([String: Double].self, from: data) {
            trackPositions = dict
        }
        if let data = ud.data(forKey: kTracks), let arr = try? JSONDecoder().decode([ImportedTrack].self, from: data) {
            importedTracks = arr
        }
        if let data = ud.data(forKey: kBookmarks), let arr = try? JSONDecoder().decode([OnlineBookmark].self, from: data) {
            onlineBookmarks = arr
        }
        if let dict = ud.dictionary(forKey: kSettings) {
            if let v = dict["safetyCap"] as? Double { safetyCap = v }
            if let v = dict["limiterEnabled"] as? Bool { limiterEnabled = v }
            if let v = dict["warmthEnabled"] as? Bool { warmthEnabled = v }
            if let v = dict["batterySaver"] as? Bool { batterySaver = v }
            if let v = dict["waveLevel"] as? Double { waveLevel = v }
            if let v = dict["musicLevel"] as? Double { musicLevel = v }
            if let v = dict["ambientLevel"] as? Double { ambientLevel = v }
        }
        if onlineBookmarks.isEmpty {
            onlineBookmarks = [
                OnlineBookmark(id: "yt-default-1", title: "YouTube Music Home", urlString: "https://m.youtube.com", addedAt: Date().timeIntervalSince1970),
                OnlineBookmark(id: "yt-default-2", title: "Mozart Sonata K.448 Search", urlString: "https://m.youtube.com/results?search_query=Mozart+Sonata+K448+Two+Pianos", addedAt: Date().timeIntervalSince1970),
                OnlineBookmark(id: "yt-default-3", title: "Lo-Fi Study Beats Search", urlString: "https://m.youtube.com/results?search_query=lofi+study+beats", addedAt: Date().timeIntervalSince1970)
            ]
        }
    }

    private func saveSettings() {
        let dict: [String: Any] = [
            "safetyCap": safetyCap,
            "limiterEnabled": limiterEnabled,
            "warmthEnabled": warmthEnabled,
            "batterySaver": batterySaver,
            "waveLevel": waveLevel,
            "musicLevel": musicLevel,
            "ambientLevel": ambientLevel
        ]
        UserDefaults.standard.set(dict, forKey: kSettings)
    }

    private func savePositions() {
        if let data = try? JSONEncoder().encode(trackPositions) {
            UserDefaults.standard.set(data, forKey: kPositions)
        }
    }

    func toggleFavorite(_ id: String) {
        if favorites.contains(id) { favorites.remove(id) }
        else { favorites.insert(id) }
        if let data = try? JSONEncoder().encode(Array(favorites)) {
            UserDefaults.standard.set(data, forKey: kFavs)
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if !Task.isCancelled {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - AVAudioSession & Engine Setup
    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("AVAudioSession setup error: \(error)")
        }
    }

    private func setupAudioEngine() {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        let state = self.renderState
        let twoPi = 2.0 * Double.pi
        let invSr = 1.0 / sampleRate

        let srcNode = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let outL = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let outR = abl[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }

            os_unfair_lock_lock(&state.lock)
            let waveOn = state.waveActive
            let carrier = state.carrierHz
            let beat = state.beatHz
            let isIso = state.isochronic
            let warmth = state.warmth
            let wGain = state.waveGain
            let ambType = state.ambientType
            let aGain = state.ambientGain
            let cap = state.safetyCap
            let useLimiter = state.limiterEnabled
            let sleepMult = state.sleepFadeMultiplier
            os_unfair_lock_unlock(&state.lock)

            let half = isIso ? 0.0 : beat * 0.5
            let fL = max(40.0, carrier - half)
            let fR = max(40.0, carrier + half)
            let incL = twoPi * fL * invSr
            let incR = twoPi * fR * invSr
            let incIso = twoPi * beat * invSr
            let masterScale = cap * 0.85 * sleepMult

            for i in 0..<Int(frameCount) {
                var sL = 0.0
                var sR = 0.0

                if waveOn {
                    var mod = 1.0
                    if isIso {
                        mod = 0.62 + 0.38 * sin(state.isoPhase)
                        state.isoPhase += incIso
                        if state.isoPhase > twoPi { state.isoPhase -= twoPi }
                    }
                    var vL = sin(state.phaseL)
                    var vR = sin(state.phaseR)
                    if warmth {
                        vL += 0.14 * sin(state.warmPhaseL)
                        vR += 0.14 * sin(state.warmPhaseR)
                    }
                    let amp = wGain * 0.25 * mod
                    sL += vL * amp
                    sR += vR * amp

                    state.phaseL += incL; if state.phaseL > twoPi { state.phaseL -= twoPi }
                    state.phaseR += incR; if state.phaseR > twoPi { state.phaseR -= twoPi }
                    state.warmPhaseL += incL * 2.0; if state.warmPhaseL > twoPi { state.warmPhaseL -= twoPi }
                    state.warmPhaseR += incR * 2.0; if state.warmPhaseR > twoPi { state.warmPhaseR -= twoPi }
                }

                if ambType != .none {
                    var nL = 0.0
                    var nR = 0.0
                    switch ambType {
                    case .none:
                        break
                    case .brown:
                        state.brownL = (state.brownL + 0.02 * state.nextWhite()) / 1.02
                        state.brownR = (state.brownR + 0.02 * state.nextWhite()) / 1.02
                        nL = state.brownL * 1.4
                        nR = state.brownR * 1.4
                    case .ocean:
                        state.brownL = (state.brownL + 0.02 * state.nextWhite()) / 1.02
                        state.brownR = (state.brownR + 0.02 * state.nextWhite()) / 1.02
                        let swell = 0.45 + 0.45 * sin(state.oceanLfoPhase)
                        state.oceanLfoPhase += twoPi * 0.11 * invSr
                        if state.oceanLfoPhase > twoPi { state.oceanLfoPhase -= twoPi }
                        nL = state.brownL * 1.6 * swell
                        nR = state.brownR * 1.6 * swell
                    case .pink, .rain:
                        let white = state.nextWhite()
                        state.b0 = 0.99886 * state.b0 + white * 0.0555179
                        state.b1 = 0.99332 * state.b1 + white * 0.0750759
                        state.b2 = 0.96900 * state.b2 + white * 0.1538520
                        state.b3 = 0.86650 * state.b3 + white * 0.3104856
                        state.b4 = 0.55000 * state.b4 + white * 0.5329522
                        state.b5 = -0.7616 * state.b5 - white * 0.0168980
                        let pink = (state.b0 + state.b1 + state.b2 + state.b3 + state.b4 + state.b5 + state.b6 + white * 0.5362) * 0.09
                        state.b6 = white * 0.115926
                        if ambType == .rain {
                            state.rainLpL += 0.22 * (pink - state.rainLpL)
                            state.rainLpR += 0.22 * (pink * 0.95 + state.nextWhite() * 0.03 - state.rainLpR)
                            nL = state.rainLpL * 1.25
                            nR = state.rainLpR * 1.25
                        } else {
                            nL = pink
                            nR = pink
                        }
                    case .pad:
                        let freqs = [146.83, 220.0, 293.66, 369.99]
                        var sum = 0.0
                        for idx in 0..<4 {
                            sum += sin(state.padPhases[idx]) * 0.14
                            state.padPhases[idx] += twoPi * freqs[idx] * invSr
                            if state.padPhases[idx] > twoPi { state.padPhases[idx] -= twoPi }
                        }
                        nL = sum
                        nR = sum * 0.96
                    }
                    let ambScale = aGain * 0.42
                    sL += nL * ambScale
                    sR += nR * ambScale
                }

                sL *= masterScale
                sR *= masterScale
                if useLimiter {
                    sL = tanh(sL)
                    sR = tanh(sR)
                }
                outL[i] = Float(sL)
                outR[i] = Float(sR)
            }
            return noErr
        }

        self.sourceNode = srcNode
        engine.attach(srcNode)
        engine.attach(scorePlayer)
        engine.connect(srcNode, to: engine.mainMixerNode, format: format)
        engine.connect(scorePlayer, to: engine.mainMixerNode, format: format)
        syncSynthParams()
    }

    private func syncSynthParams() {
        os_unfair_lock_lock(&renderState.lock)
        renderState.carrierHz = carrierHz
        renderState.beatHz = beatHz
        renderState.isochronic = (waveMode == .isochronic)
        renderState.warmth = warmthEnabled
        renderState.waveGain = waveLevel
        renderState.ambientType = ambientType
        renderState.ambientGain = ambientLevel
        renderState.safetyCap = safetyCap
        renderState.limiterEnabled = limiterEnabled
        os_unfair_lock_unlock(&renderState.lock)
    }

    private func setWaveRunning(_ active: Bool) {
        os_unfair_lock_lock(&renderState.lock)
        renderState.waveActive = active
        os_unfair_lock_unlock(&renderState.lock)
    }

    private func ensureEngineRunning() {
        configureAudioSession()
        if !engine.isRunning {
            try? engine.start()
        }
    }

    private func pauseEngineIfIdle() {
        os_unfair_lock_lock(&renderState.lock)
        let active = renderState.waveActive || (renderState.ambientType != .none)
        os_unfair_lock_unlock(&renderState.lock)
        if !active && !scorePlayer.isPlaying {
            if engine.isRunning {
                engine.pause()
            }
        }
    }

    // MARK: - Playback Actions
    func allPresets() -> [WavePreset] {
        customPresets + AuraCatalog.presets
    }

    func playPreset(_ preset: WavePreset) {
        stopScoreOnly()
        stopFilePlayerOnly()

        sessionKind = .preset
        activePresetId = preset.id
        activeMusicId = preset.musicId
        carrierHz = preset.carrierHz
        beatHz = preset.beatHz
        ambientType = preset.ambient
        isPlaying = true

        ensureEngineRunning()
        setWaveRunning(true)

        if let mId = preset.musicId {
            startScore(mId)
        }

        nowPlayingTitle = preset.name
        nowPlayingSubtitle = "\(preset.band) · \(Int(preset.carrierHz)) Hz Carrier"
        nowPlayingBadge = "\(String(format: "%.1f", preset.beatHz)) Hz"
        duration = 0
        currentTime = 0
        updateLockScreenInfo()
    }

    func playStudioWave() {
        stopScoreOnly()
        stopFilePlayerOnly()

        sessionKind = .studio
        activePresetId = nil
        activeMusicId = nil
        isPlaying = true

        ensureEngineRunning()
        setWaveRunning(true)

        let band = BrainwaveBand.forBeat(beatHz)
        nowPlayingTitle = "\(band.name) \(String(format: "%.1f", beatHz)) Hz Wave"
        nowPlayingSubtitle = "\(Int(carrierHz)) Hz · \(waveMode.rawValue)"
        nowPlayingBadge = "\(String(format: "%.1f", beatHz)) Hz"
        duration = 0
        currentTime = 0
        updateLockScreenInfo()
    }

    func playBuiltInTrack(_ track: BuiltInTrack) {
        stopFilePlayerOnly()
        sessionKind = .music
        activePresetId = nil
        activeMusicId = track.id
        isPlaying = true

        ensureEngineRunning()
        if layerWaveWithMusic {
            beatHz = layerBeatHz
            setWaveRunning(true)
        } else {
            setWaveRunning(false)
        }
        startScore(track.id)

        nowPlayingTitle = track.title
        nowPlayingSubtitle = layerWaveWithMusic ? "\(track.artist) + \(Int(layerBeatHz)) Hz" : track.artist
        nowPlayingBadge = layerWaveWithMusic ? "\(Int(layerBeatHz)) Hz" : "K.448"
        duration = 0
        currentTime = 0
        updateLockScreenInfo()
    }

    func playImportedTrack(_ track: ImportedTrack) {
        stopScoreOnly()
        sessionKind = .music
        activePresetId = nil
        activeMusicId = track.id
        isPlaying = true

        if layerWaveWithMusic {
            ensureEngineRunning()
            beatHz = layerBeatHz
            setWaveRunning(true)
        } else {
            setWaveRunning(false)
            pauseEngineIfIdle()
        }

        startFileTrack(track)

        nowPlayingTitle = track.title
        nowPlayingSubtitle = layerWaveWithMusic ? "\(track.artist) + \(Int(layerBeatHz)) Hz" : track.artist
        nowPlayingBadge = layerWaveWithMusic ? "\(Int(layerBeatHz)) Hz" : "Offline"
        updateLockScreenInfo()
    }

    func activateOnlineSession(title: String) {
        stopScoreOnly()
        stopFilePlayerOnly()
        sessionKind = .online
        activePresetId = nil
        activeMusicId = nil
        isPlaying = true
        configureAudioSession()

        if layerWaveWithMusic {
            ensureEngineRunning()
            beatHz = layerBeatHz
            setWaveRunning(true)
        } else {
            setWaveRunning(false)
        }
        nowPlayingTitle = title
        nowPlayingSubtitle = layerWaveWithMusic ? "Online Stream + \(Int(layerBeatHz)) Hz Wave" : "Online Music Player"
        nowPlayingBadge = layerWaveWithMusic ? "\(Int(layerBeatHz)) Hz" : "Online"
        updateLockScreenInfo()
    }

    func refreshMusicWaveLayer() {
        guard isPlaying && sessionKind == .music else { return }
        if layerWaveWithMusic {
            ensureEngineRunning()
            beatHz = layerBeatHz
            setWaveRunning(true)
        } else {
            setWaveRunning(false)
            pauseEngineIfIdle()
        }
    }

    func togglePlayPause() {
        if isPlaying {
            pauseAll()
            return
        }
        if sessionKind == .preset, let pid = activePresetId, let p = allPresets().first(where: { $0.id == pid }) {
            playPreset(p)
        } else if sessionKind == .music, let mid = activeMusicId {
            if let b = AuraCatalog.builtInTracks.first(where: { $0.id == mid }) {
                playBuiltInTrack(b)
            } else if let imp = importedTracks.first(where: { $0.id == mid }) {
                playImportedTrack(imp)
            }
        } else {
            playStudioWave()
        }
    }

    func pauseAll() {
        isPlaying = false
        setWaveRunning(false)
        stopScoreOnly()
        stopFilePlayerOnly()
        pauseEngineIfIdle()
        updateLockScreenInfo()
    }

    func stopCompletely() {
        pauseAll()
        ambientType = .none
        clearSleepTimer()
        sessionKind = nil
        activePresetId = nil
        activeMusicId = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func stepTrack(_ dir: Int) {
        if sessionKind == .music, let mid = activeMusicId {
            let ids = AuraCatalog.builtInTracks.map { $0.id } + importedTracks.map { $0.id }
            guard let idx = ids.firstIndex(of: mid), !ids.isEmpty else { return }
            let nextId = ids[(idx + dir + ids.count) % ids.count]
            if let b = AuraCatalog.builtInTracks.first(where: { $0.id == nextId }) { playBuiltInTrack(b) }
            else if let imp = importedTracks.first(where: { $0.id == nextId }) { playImportedTrack(imp) }
        } else {
            let all = allPresets()
            guard !all.isEmpty else { return }
            let idx = all.firstIndex(where: { $0.id == activePresetId }) ?? 0
            playPreset(all[(idx + dir + all.count) % all.count])
        }
    }

    func saveCustomPreset() {
        let band = BrainwaveBand.forBeat(beatHz)
        let id = "custom-\(Int(Date().timeIntervalSince1970))"
        let preset = WavePreset(
            id: id,
            name: "My \(band.name) (\(String(format: "%.1f", beatHz)) Hz)",
            category: beatHz >= 13 ? "focus" : beatHz >= 8 ? "learning" : beatHz >= 4 ? "meditation" : "sleep",
            tags: ["focus", "relaxation"],
            band: "\(band.name) · \(String(format: "%.1f", beatHz)) Hz",
            carrierHz: carrierHz.rounded(),
            beatHz: beatHz,
            ambient: ambientType,
            ambientVol: ambientLevel,
            musicId: nil,
            desc: "Custom saved wave (\(Int(carrierHz)) Hz base)."
        )
        customPresets.insert(preset, at: 0)
        if let data = try? JSONEncoder().encode(customPresets) {
            UserDefaults.standard.set(data, forKey: kCustom)
        }
        if !favorites.contains(id) { toggleFavorite(id) }
        showToast("Saved custom preset to Discover!")
    }

    // MARK: - Score Buffer Playback (Resumes from Exact Stopped Point)
    private func startScore(_ scoreId: String) {
        stopScoreOnly()
        let buffer: AVAudioPCMBuffer?
        if let cached = scoreBufferCache[scoreId] {
            buffer = cached
        } else {
            buffer = MozartScoreCatalog.renderLoopBuffer(scoreId: scoreId, sampleRate: sampleRate)
            if let b = buffer { scoreBufferCache[scoreId] = b }
        }
        guard let buf = buffer else { return }

        let totalSec = Double(buf.frameLength) / sampleRate
        let offsetSec = (scorePositions[scoreId] ?? 0).truncatingRemainder(dividingBy: max(0.1, totalSec))
        let startFrame = AVAudioFramePosition(offsetSec * sampleRate)

        activeScoreId = scoreId
        scoreDuration = totalSec
        scoreBaseOffset = offsetSec
        scoreStartedAt = Date()
        scorePlayer.volume = Float(musicLevel * safetyCap * 0.85)

        if loopEnabled {
            if startFrame > 0 && startFrame < AVAudioFramePosition(buf.frameLength) {
                let remaining = AVAudioFrameCount(AVAudioFramePosition(buf.frameLength) - startFrame)
                if let slice = sliceBuffer(buf, startFrame: startFrame, frameCount: remaining) {
                    scorePlayer.scheduleBuffer(slice, at: nil, options: [], completionHandler: nil)
                }
            }
            scorePlayer.scheduleBuffer(buf, at: nil, options: .loops, completionHandler: nil)
        } else {
            let remaining = AVAudioFrameCount(max(1, AVAudioFramePosition(buf.frameLength) - startFrame))
            if let slice = sliceBuffer(buf, startFrame: startFrame, frameCount: remaining) {
                scorePlayer.scheduleBuffer(slice, at: nil, options: []) { [weak self] in
                    Task { @MainActor in
                        guard let self = self, self.activeScoreId == scoreId, !self.loopEnabled else { return }
                        self.scorePositions[scoreId] = 0
                        self.pauseAll()
                    }
                }
            }
        }
        scorePlayer.play()
    }

    private func sliceBuffer(_ src: AVAudioPCMBuffer, startFrame: AVAudioFramePosition, frameCount: AVAudioFrameCount) -> AVAudioPCMBuffer? {
        guard let out = AVAudioPCMBuffer(pcmFormat: src.format, frameCapacity: frameCount),
              let sL = src.floatChannelData?[0], let sR = src.floatChannelData?[1],
              let dL = out.floatChannelData?[0], let dR = out.floatChannelData?[1] else { return nil }
        out.frameLength = frameCount
        let start = Int(startFrame)
        for i in 0..<Int(frameCount) {
            dL[i] = sL[start + i]
            dR[i] = sR[start + i]
        }
        return out
    }

    private func stopScoreOnly() {
        if let sid = activeScoreId, let started = scoreStartedAt, scoreDuration > 0 {
            let elapsed = Date().timeIntervalSince(started)
            scorePositions[sid] = (scoreBaseOffset + elapsed).truncatingRemainder(dividingBy: scoreDuration)
        }
        activeScoreId = nil
        scoreStartedAt = nil
        if scorePlayer.isPlaying {
            scorePlayer.stop()
        }
    }

    // MARK: - Imported File Playback (Resumes from Exact Stopped Timestamp)
    private func musicDirectoryURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("MusicLibrary", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func importAudioFiles(urls: [URL]) {
        var added = 0
        for url in urls {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            let id = "user-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(5))"
            let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension
            let destName = "\(id).\(ext)"
            let destURL = musicDirectoryURL().appendingPathComponent(destName)
            do {
                try FileManager.default.copyItem(at: url, to: destURL)
                let asset = AVURLAsset(url: destURL)
                let dur = CMTimeGetSeconds(asset.duration)
                let cleanTitle = url.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: "_", with: " ")
                    .replacingOccurrences(of: "-", with: " ")
                let track = ImportedTrack(
                    id: id,
                    title: cleanTitle.isEmpty ? "Imported Audio" : cleanTitle,
                    artist: "My iPhone Library",
                    fileName: destName,
                    duration: dur.isFinite ? dur : 0,
                    addedAt: Date().timeIntervalSince1970
                )
                importedTracks.insert(track, at: 0)
                added += 1
            } catch {
                print("Import error: \(error)")
            }
        }
        if added > 0 {
            if let data = try? JSONEncoder().encode(importedTracks) {
                UserDefaults.standard.set(data, forKey: kTracks)
            }
            showToast("Added \(added) track\(added == 1 ? "" : "s") offline")
        }
    }

    func deleteImportedTrack(_ track: ImportedTrack) {
        if activeMusicId == track.id { pauseAll() }
        trackPositions.removeValue(forKey: track.id)
        savePositions()
        let url = musicDirectoryURL().appendingPathComponent(track.fileName)
        try? FileManager.default.removeItem(at: url)
        importedTracks.removeAll { $0.id == track.id }
        if let data = try? JSONEncoder().encode(importedTracks) {
            UserDefaults.standard.set(data, forKey: kTracks)
        }
        showToast("Removed track from library")
    }

    func savedResumeText(for trackId: String) -> String? {
        guard let pos = trackPositions[trackId], pos > 2 else { return nil }
        let m = Int(pos) / 60
        let s = Int(pos) % 60
        return String(format: "Resume %d:%02d", m, s)
    }

    private func startFileTrack(_ track: ImportedTrack) {
        stopFilePlayerOnly()
        configureAudioSession()
        let url = musicDirectoryURL().appendingPathComponent(track.fileName)
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.numberOfLoops = loopEnabled ? -1 : 0
            player.volume = Float(musicLevel * safetyCap)
            let saved = trackPositions[track.id] ?? 0
            if saved > 0.2 && saved < player.duration - 0.5 {
                player.currentTime = saved
            }
            player.prepareToPlay()
            player.play()
            self.filePlayer = player
            self.activeFileTrackId = track.id
            self.duration = player.duration
            self.currentTime = player.currentTime
            startProgressTimer()
        } catch {
            showToast("Could not play file")
        }
    }

    func seekFileTrack(to seconds: Double) {
        guard let player = filePlayer else { return }
        player.currentTime = max(0, min(player.duration, seconds))
        currentTime = player.currentTime
        if let tid = activeFileTrackId {
            trackPositions[tid] = player.currentTime
            savePositions()
        }
        updateLockScreenInfo()
    }

    private func updateMusicVolume() {
        scorePlayer.volume = Float(musicLevel * safetyCap * 0.85)
        filePlayer?.volume = Float(musicLevel * safetyCap)
    }

    private func stopFilePlayerOnly() {
        progressTimer?.invalidate()
        progressTimer = nil
        if let player = filePlayer, let tid = activeFileTrackId {
            trackPositions[tid] = player.currentTime
            savePositions()
            player.stop()
        }
        filePlayer = nil
        activeFileTrackId = nil
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let player = self.filePlayer, let tid = self.activeFileTrackId else { return }
                self.currentTime = player.currentTime
                self.duration = player.duration
                self.trackPositions[tid] = player.currentTime
                if Int(player.currentTime) % 3 == 0 {
                    self.savePositions()
                }
            }
        }
    }

    // MARK: - Online Bookmarks (Demus-Style)
    func addOnlineBookmark(title: String, urlString: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        let bm = OnlineBookmark(
            id: "yt-\(Int(Date().timeIntervalSince1970))",
            title: cleanTitle.isEmpty ? "Saved Song" : cleanTitle,
            urlString: cleanURL,
            addedAt: Date().timeIntervalSince1970
        )
        onlineBookmarks.insert(bm, at: 0)
        if let data = try? JSONEncoder().encode(onlineBookmarks) {
            UserDefaults.standard.set(data, forKey: kBookmarks)
        }
        showToast("Saved to Online Library!")
    }

    func removeOnlineBookmark(_ bm: OnlineBookmark) {
        onlineBookmarks.removeAll { $0.id == bm.id }
        if let data = try? JSONEncoder().encode(onlineBookmarks) {
            UserDefaults.standard.set(data, forKey: kBookmarks)
        }
    }

    // MARK: - Sleep Timer
    func startSleepTimer(minutes: Int) {
        clearSleepTimer()
        guard minutes > 0 else { return }
        let totalSec = minutes * 60
        sleepEndAt = Date().addingTimeInterval(TimeInterval(totalSec))
        timerRemainingSeconds = totalSec

        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let end = self.sleepEndAt else { return }
                let rem = max(0, Int(ceil(end.timeIntervalSinceNow)))
                self.timerRemainingSeconds = rem
                if rem <= 15 && rem > 0 {
                    let ratio = Double(rem) / 15.0
                    os_unfair_lock_lock(&self.renderState.lock)
                    self.renderState.sleepFadeMultiplier = ratio
                    os_unfair_lock_unlock(&self.renderState.lock)
                    self.scorePlayer.volume = Float(self.musicLevel * self.safetyCap * 0.85 * ratio)
                    self.filePlayer?.volume = Float(self.musicLevel * self.safetyCap * ratio)
                }
                if rem <= 0 {
                    self.stopCompletely()
                }
            }
        }
        showToast("Sleep timer set for \(minutes) min")
    }

    func clearSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepEndAt = nil
        timerRemainingSeconds = 0
        os_unfair_lock_lock(&renderState.lock)
        renderState.sleepFadeMultiplier = 1.0
        os_unfair_lock_unlock(&renderState.lock)
        updateMusicVolume()
    }

    // MARK: - Lock Screen & Control Center Integration
    private func setupRemoteCommands() {
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                if !self.isPlaying { self.togglePlayPause() }
            }
            return .success
        }
        rc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.pauseAll()
            }
            return .success
        }
        rc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.togglePlayPause()
            }
            return .success
        }
        rc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.stepTrack(1)
            }
            return .success
        }
        rc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.stepTrack(-1)
            }
            return .success
        }
        rc.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let posEvent = event as? MPChangePlaybackPositionCommandEvent {
                Task { @MainActor in
                    self?.seekFileTrack(to: posEvent.positionTime)
                }
                return .success
            }
            return .commandFailed
        }
    }

    private func updateLockScreenInfo() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: nowPlayingTitle,
            MPMediaItemPropertyArtist: nowPlayingSubtitle,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func observeAudioNotifications() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let info = note.userInfo,
                  let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
            Task { @MainActor in
                guard let self = self else { return }
                if type == .began {
                    self.pauseAll()
                } else if type == .ended,
                          let optVal = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                          AVAudioSession.InterruptionOptions(rawValue: optVal).contains(.shouldResume) {
                    self.togglePlayPause()
                }
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let info = note.userInfo,
                  let reasonVal = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonVal),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                self?.pauseAll()
            }
        }
    }
}

extension AuraAudioManager: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if let tid = self.activeFileTrackId, !self.loopEnabled {
                self.trackPositions[tid] = 0
                self.savePositions()
                self.pauseAll()
            }
        }
    }
}
