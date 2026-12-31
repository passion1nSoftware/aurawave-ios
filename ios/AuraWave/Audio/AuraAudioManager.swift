import AVFoundation
import Combine
import CoreMedia
import Foundation
import MediaPlayer
import SwiftUI
import UIKit
import os.lock

/// Real-time lock-protected synthesis parameters read on the CoreAudio render thread.
private final class SynthRenderState: @unchecked Sendable {
    var lock = os_unfair_lock_s()

    var enginePlaying: Bool = false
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
    @Published var onlineTracks: [OnlineTrack] = []
    @Published var isSearchingOnline: Bool = false
    @Published var isBufferingOnline: Bool = false
    @Published var onlineError: String? = nil
    @Published var downloadingTrackIds: Set<String> = []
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
    private var streamPlayer: AVPlayer? = nil
    private var streamTimeObserver: Any? = nil
    private var streamEndObserver: NSObjectProtocol? = nil
    private var streamStallObserver: NSObjectProtocol? = nil
    private var streamStatusObserver: NSKeyValueObservation? = nil
    private var streamTimeControlObserver: NSKeyValueObservation? = nil
    private var activeStreamTrack: OnlineTrack? = nil
    private var onlineCacheTask: Task<Void, Never>? = nil
    private var onlineSearchCache: [String: [OnlineTrack]] = [:]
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

    override init() {
        super.init()
        loadPersistedState()
        configureAudioSession()
        setupAudioEngine()
        setupRemoteCommands()
        observeAudioNotifications()
        Task { await self.searchOnlineCatalog(query: "Mozart Sonata K448", silent: true) }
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
        if let dict = ud.dictionary(forKey: kSettings) {
            if let v = dict["safetyCap"] as? Double { safetyCap = v }
            if let v = dict["limiterEnabled"] as? Bool { limiterEnabled = v }
            if let v = dict["warmthEnabled"] as? Bool { warmthEnabled = v }
            if let v = dict["batterySaver"] as? Bool { batterySaver = v }
            if let v = dict["waveLevel"] as? Double { waveLevel = v }
            if let v = dict["musicLevel"] as? Double { musicLevel = v }
            if let v = dict["ambientLevel"] as? Double { ambientLevel = v }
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
            let isEngOn = state.enginePlaying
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

            if !isEngOn {
                for i in 0..<Int(frameCount) {
                    outL[i] = 0
                    outR[i] = 0
                }
                return noErr
            }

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
        os_unfair_lock_lock(&renderState.lock)
        renderState.enginePlaying = true
        os_unfair_lock_unlock(&renderState.lock)
        if !engine.isRunning {
            try? engine.start()
        }
    }

    private func pauseEngineIfIdle() {
        os_unfair_lock_lock(&renderState.lock)
        let active = renderState.waveActive || (renderState.enginePlaying && renderState.ambientType != .none)
        os_unfair_lock_unlock(&renderState.lock)
        if !active && !scorePlayer.isPlaying {
            os_unfair_lock_lock(&renderState.lock)
            renderState.enginePlaying = false
            os_unfair_lock_unlock(&renderState.lock)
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
        stopStreamPlayerOnly()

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
        stopStreamPlayerOnly()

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
        stopStreamPlayerOnly()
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
        stopStreamPlayerOnly()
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

    func playOnlineTrack(_ track: OnlineTrack) {
        stopScoreOnly()

        // Fast resume in place if this exact stream or cached track is already loaded & paused
        if activeStreamTrack?.id == track.id {
            if let existing = streamPlayer {
                sessionKind = .online
                activePresetId = nil
                activeMusicId = track.id
                isPlaying = true
                configureAudioSession()
                refreshMusicWaveLayer()
                existing.volume = Float(musicLevel * safetyCap)
                existing.play()
                updateLockScreenInfo()
                return
            }
            if let cachedPlayer = filePlayer, activeFileTrackId == track.id {
                sessionKind = .online
                activePresetId = nil
                activeMusicId = track.id
                isPlaying = true
                isBufferingOnline = false
                configureAudioSession()
                refreshMusicWaveLayer()
                cachedPlayer.volume = Float(musicLevel * safetyCap)
                cachedPlayer.play()
                startProgressTimer()
                updateLockScreenInfo()
                return
            }
        }

        stopFilePlayerOnly()
        stopStreamPlayerOnly()

        sessionKind = .online
        activePresetId = nil
        activeMusicId = track.id
        activeStreamTrack = track
        isPlaying = true
        configureAudioSession()

        if layerWaveWithMusic {
            ensureEngineRunning()
            beatHz = layerBeatHz
            setWaveRunning(true)
        } else {
            setWaveRunning(false)
            pauseEngineIfIdle()
        }

        // 1) If already downloaded or auto-cached on device, play instantly with zero buffering
        if let localURL = cachedLocalURL(for: track) {
            isBufferingOnline = false
            startCachedOnlineFile(url: localURL, track: track)
            nowPlayingTitle = track.title
            nowPlayingSubtitle = layerWaveWithMusic ? "\(track.artist) + \(Int(layerBeatHz)) Hz" : track.artist
            nowPlayingBadge = layerWaveWithMusic ? "\(Int(layerBeatHz)) Hz" : "Instant"
            updateLockScreenInfo()
            return
        }

        // 2) Otherwise stream with protective AVPlayer buffering, stall recovery, and background auto-cache
        nowPlayingTitle = track.title
        nowPlayingSubtitle = layerWaveWithMusic ? "\(track.artist) + \(Int(layerBeatHz)) Hz" : track.artist
        nowPlayingBadge = layerWaveWithMusic ? "\(Int(layerBeatHz)) Hz" : "Ad-Free"
        duration = 0
        currentTime = trackPositions[track.id] ?? 0
        isBufferingOnline = true
        updateLockScreenInfo()

        startStreamingPlayer(for: track, using: track.streamURL, isFallback: false)
        startBackgroundAutoCache(for: track)
    }

    private func startStreamingPlayer(for track: OnlineTrack, using urlString: String, isFallback: Bool) {
        tearDownStreamPlayer()
        guard let url = URL(string: urlString) else {
            isBufferingOnline = false
            showToast("Invalid stream link")
            return
        }

        let asset = AVURLAsset(url: url, options: ["AVURLAssetPreferPreciseDurationAndTimingKey": false])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 15.0
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = true

        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true
        player.volume = Float(musicLevel * safetyCap)
        self.streamPlayer = player

        let savedPos = trackPositions[track.id] ?? 0
        var didSeekInitial = false

        streamStatusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor in
                guard let self = self, self.streamPlayer === player, self.activeStreamTrack?.id == track.id else { return }
                switch observedItem.status {
                case .readyToPlay:
                    if !didSeekInitial && savedPos > 1.0 {
                        didSeekInitial = true
                        let target = CMTime(seconds: savedPos, preferredTimescale: 600)
                        let tol = CMTime(seconds: 1.0, preferredTimescale: 600)
                        player.seek(to: target, toleranceBefore: tol, toleranceAfter: tol)
                    }
                    let dur = CMTimeGetSeconds(observedItem.duration)
                    if dur.isFinite && dur > 0 {
                        self.duration = dur
                        self.updateLockScreenInfo()
                    }
                case .failed:
                    if !isFallback, let fb = track.fallbackURL, fb != urlString {
                        self.startStreamingPlayer(for: track, using: fb, isFallback: true)
                    } else {
                        self.isBufferingOnline = false
                        self.pauseAll()
                        self.showToast("Stream unavailable — try another track")
                    }
                default:
                    break
                }
            }
        }

        streamTimeControlObserver = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observedPlayer, _ in
            Task { @MainActor in
                guard let self = self, self.streamPlayer === player, self.activeStreamTrack?.id == track.id else { return }
                switch observedPlayer.timeControlStatus {
                case .waitingToPlayAtSpecifiedRate:
                    self.isBufferingOnline = self.isPlaying
                case .playing:
                    self.isBufferingOnline = false
                case .paused:
                    if !self.isPlaying {
                        self.isBufferingOnline = false
                    }
                @unknown default:
                    break
                }
            }
        }

        streamStallObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.streamPlayer === player, self.activeStreamTrack?.id == track.id else { return }
                self.isBufferingOnline = true
                try? await Task.sleep(nanoseconds: 900_000_000)
                if self.isPlaying && self.streamPlayer === player {
                    player.play()
                }
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        streamTimeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor in
                guard let self = self, self.streamPlayer === player, self.activeStreamTrack?.id == track.id else { return }
                let sec = CMTimeGetSeconds(cmTime)
                if sec.isFinite {
                    self.currentTime = sec
                    self.trackPositions[track.id] = sec
                    if Int(sec) % 3 == 0 { self.savePositions() }
                }
                if let durCM = player.currentItem?.duration {
                    let dur = CMTimeGetSeconds(durCM)
                    if dur.isFinite && dur > 0 {
                        self.duration = dur
                        self.updateLockScreenInfo()
                    }
                }
            }
        }

        streamEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.streamPlayer === player, self.activeStreamTrack?.id == track.id else { return }
                if self.loopEnabled {
                    player.seek(to: .zero)
                    player.play()
                } else {
                    self.trackPositions[track.id] = 0
                    self.savePositions()
                    self.pauseAll()
                }
            }
        }

        player.play()
    }

    func refreshMusicWaveLayer() {
        guard isPlaying && (sessionKind == .music || sessionKind == .online) else { return }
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
            if let player = filePlayer, activeFileTrackId == mid {
                configureAudioSession()
                isPlaying = true
                refreshMusicWaveLayer()
                player.play()
                startProgressTimer()
                updateLockScreenInfo()
            } else if let b = AuraCatalog.builtInTracks.first(where: { $0.id == mid }) {
                playBuiltInTrack(b)
            } else if let imp = importedTracks.first(where: { $0.id == mid }) {
                playImportedTrack(imp)
            }
        } else if sessionKind == .online, let tr = activeStreamTrack {
            playOnlineTrack(tr)
        } else {
            playStudioWave()
        }
    }

    func pauseAll() {
        isPlaying = false
        isBufferingOnline = false
        os_unfair_lock_lock(&renderState.lock)
        renderState.waveActive = false
        renderState.enginePlaying = false
        os_unfair_lock_unlock(&renderState.lock)

        stopScoreOnly()
        pauseFilePlayerInPlace()
        pauseStreamPlayerInPlace()
        if engine.isRunning {
            engine.pause()
        }
        updateLockScreenInfo()
    }

    func stopCompletely() {
        isPlaying = false
        isBufferingOnline = false
        os_unfair_lock_lock(&renderState.lock)
        renderState.waveActive = false
        renderState.enginePlaying = false
        os_unfair_lock_unlock(&renderState.lock)

        stopScoreOnly()
        stopFilePlayerOnly()
        stopStreamPlayerOnly()
        if engine.isRunning {
            engine.pause()
        }
        ambientType = .none
        clearSleepTimer()
        sessionKind = nil
        activePresetId = nil
        activeMusicId = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    func stepTrack(_ dir: Int) {
        if sessionKind == .online, let mid = activeMusicId, !onlineTracks.isEmpty {
            guard let idx = onlineTracks.firstIndex(where: { $0.id == mid }) else { return }
            let next = onlineTracks[(idx + dir + onlineTracks.count) % onlineTracks.count]
            playOnlineTrack(next)
        } else if sessionKind == .music, let mid = activeMusicId {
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
        if let sPlayer = streamPlayer, let sid = activeStreamTrack?.id {
            let target = max(0, seconds)
            sPlayer.seek(to: CMTime(seconds: target, preferredTimescale: 600))
            currentTime = target
            trackPositions[sid] = target
            savePositions()
            updateLockScreenInfo()
            return
        }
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
        streamPlayer?.volume = Float(musicLevel * safetyCap)
    }

    private func pauseStreamPlayerInPlace() {
        if let player = streamPlayer, let sid = activeStreamTrack?.id {
            let cur = CMTimeGetSeconds(player.currentTime())
            if cur.isFinite && cur > 0 {
                trackPositions[sid] = cur
                savePositions()
            }
            player.pause()
        }
    }

    private func tearDownStreamPlayer() {
        if let obs = streamTimeObserver, let player = streamPlayer {
            player.removeTimeObserver(obs)
        }
        streamTimeObserver = nil
        if let endObs = streamEndObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        streamEndObserver = nil
        if let stallObs = streamStallObserver {
            NotificationCenter.default.removeObserver(stallObs)
        }
        streamStallObserver = nil
        streamStatusObserver?.invalidate()
        streamStatusObserver = nil
        streamTimeControlObserver?.invalidate()
        streamTimeControlObserver = nil
        pauseStreamPlayerInPlace()
        streamPlayer = nil
    }

    private func stopStreamPlayerOnly() {
        onlineCacheTask?.cancel()
        onlineCacheTask = nil
        tearDownStreamPlayer()
        activeStreamTrack = nil
        isBufferingOnline = false
    }

    private func streamCacheDirectoryURL() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = caches.appendingPathComponent("OnlineStreamCache", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func safeTrackKey(_ trackId: String) -> String {
        trackId.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
    }

    private func cachedLocalURL(for track: OnlineTrack) -> URL? {
        let safeId = safeTrackKey(track.id)
        let libURL = musicDirectoryURL().appendingPathComponent("dl-\(safeId.prefix(48)).mp3")
        if isValidCachedMP3(at: libURL) { return libURL }
        let cacheURL = streamCacheDirectoryURL().appendingPathComponent("cache-\(safeId.prefix(64)).mp3")
        if isValidCachedMP3(at: cacheURL) { return cacheURL }
        return nil
    }

    private func isValidCachedMP3(at url: URL) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return false }
        return size.int64Value > 16_384
    }

    private func startCachedOnlineFile(url: URL, track: OnlineTrack) {
        configureAudioSession()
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
            // Fall back to live stream if local file couldn't open
            isBufferingOnline = true
            startStreamingPlayer(for: track, using: track.streamURL, isFallback: false)
        }
    }

    private func startBackgroundAutoCache(for track: OnlineTrack) {
        onlineCacheTask?.cancel()
        guard let primaryURL = URL(string: track.streamURL) else { return }
        let safeId = safeTrackKey(track.id)
        let destURL = streamCacheDirectoryURL().appendingPathComponent("cache-\(safeId.prefix(64)).mp3")
        if isValidCachedMP3(at: destURL) { return }

        onlineCacheTask = Task(priority: .utility) { [weak self] in
            guard let self = self else { return }
            do {
                let (tempURL, _) = try await URLSession.shared.download(from: primaryURL)
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                let attrs = try? FileManager.default.attributesOfItem(atPath: tempURL.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                guard size > 16_384 else {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try? FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.moveItem(at: tempURL, to: destURL)
                self.pruneStreamCache(maxFiles: 25)
            } catch {
                // Silent ignore — streaming continues unaffected
            }
        }
    }

    private func pruneStreamCache(maxFiles: Int) {
        let dir = streamCacheDirectoryURL()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: .skipsHiddenFiles
        ), files.count > maxFiles else { return }
        let sorted = files.sorted { a, b in
            let dA = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let dB = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return dA > dB
        }
        for old in sorted.dropFirst(maxFiles) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    private func pauseFilePlayerInPlace() {
        progressTimer?.invalidate()
        progressTimer = nil
        if let player = filePlayer, let tid = activeFileTrackId {
            trackPositions[tid] = player.currentTime
            savePositions()
            player.pause()
        }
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

    // MARK: - Fast Parallel Internet Archive Search & Offline Download
    func searchOnlineCatalog(query: String, silent: Bool = false) async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let cacheKey = q.lowercased()
        if let cached = onlineSearchCache[cacheKey], !cached.isEmpty {
            self.onlineTracks = cached
            self.onlineError = nil
            self.isSearchingOnline = false
            return
        }

        if !silent { isSearchingOnline = true }
        onlineError = nil

        let lucene = "mediatype:(audio) AND (\(q)) AND format:(MP3)"
        var comps = URLComponents(string: "https://archive.org/advancedsearch.php")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: lucene),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "rows", value: "5"),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "output", value: "json")
        ]
        guard let searchURL = comps.url else {
            isSearchingOnline = false
            return
        }

        do {
            var req = URLRequest(url: searchURL, timeoutInterval: 6.0)
            req.cachePolicy = .returnCacheDataElseLoad
            let (data, _) = try await URLSession.shared.data(for: req)
            let decoded = try JSONDecoder().decode(IASearchResponse.self, from: data)
            let docs = Array(decoded.response.docs.prefix(4))

            var results: [OnlineTrack] = []
            await withTaskGroup(of: [OnlineTrack].self) { group in
                for doc in docs {
                    group.addTask {
                        await self.fetchItemTracks(
                            identifier: doc.identifier,
                            fallbackTitle: doc.title?.firstString ?? doc.identifier,
                            fallbackCreator: doc.creator?.firstString ?? "Open Audio Archive"
                        )
                    }
                }
                for await batch in group {
                    if !batch.isEmpty {
                        results.append(contentsOf: batch)
                        self.onlineTracks = Array(results.prefix(14))
                        self.isSearchingOnline = false
                    }
                }
            }
            if !results.isEmpty {
                let capped = Array(results.prefix(14))
                self.onlineTracks = capped
                self.onlineSearchCache[cacheKey] = capped
            } else if !silent {
                self.onlineTracks = []
                self.onlineError = "No open MP3 tracks found for \"\(q)\". Try classical, piano, lofi, or ambient."
            }
        } catch {
            if !silent {
                self.onlineError = "Could not reach open audio archive. Check your internet connection."
            }
        }
        isSearchingOnline = false
    }

    private nonisolated func fetchItemTracks(identifier: String, fallbackTitle: String, fallbackCreator: String) async -> [OnlineTrack] {
        guard let metaURL = URL(string: "https://archive.org/metadata/\(identifier)") else { return [] }
        do {
            var req = URLRequest(url: metaURL, timeoutInterval: 6.0)
            req.cachePolicy = .returnCacheDataElseLoad
            let (data, _) = try await URLSession.shared.data(for: req)
            let meta = try JSONDecoder().decode(IAMetadataResponse.self, from: data)
            let rawMp3s = (meta.files ?? []).filter { f in
                let name = f.name.lowercased()
                let fmt = (f.format ?? "").uppercased()
                return name.hasSuffix(".mp3") && (fmt.isEmpty || fmt.contains("MP3"))
            }

            // Sort for fast mobile startup: compact standard MP3s (<= 16 MB, non-64kb) first, then larger, then 64kb fallback
            let sortedMp3s = rawMp3s.sorted { a, b in
                let a64 = a.name.lowercased().contains("_64kb")
                let b64 = b.name.lowercased().contains("_64kb")
                let sizeA = Int64(a.size ?? "") ?? 8_000_000
                let sizeB = Int64(b.size ?? "") ?? 8_000_000
                let rankA = a64 ? 2 : (sizeA <= 16_000_000 ? 0 : 1)
                let rankB = b64 ? 2 : (sizeB <= 16_000_000 ? 0 : 1)
                if rankA != rankB { return rankA < rankB }
                return sizeA < sizeB
            }

            let art = "https://archive.org/services/img/\(identifier)"
            var directPrefix: String? = nil
            if let srv = meta.server, !srv.isEmpty, let dir = meta.dir, !dir.isEmpty {
                let cleanDir = dir.hasPrefix("/") ? dir : "/\(dir)"
                directPrefix = "https://\(srv)\(cleanDir)"
            }

            var picked: [OnlineTrack] = []
            for file in sortedMp3s.prefix(4) {
                guard let encodedName = file.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { continue }
                let cleanTitle = (file.title?.isEmpty == false ? file.title! : nil)
                    ?? file.name.replacingOccurrences(of: ".mp3", with: "", options: .caseInsensitive)
                        .replacingOccurrences(of: "_", with: " ")
                        .replacingOccurrences(of: "-", with: " ")
                let durStr = formatLengthString(file.length)
                let trackId = "ia-\(identifier)-\(file.name)"
                let redirectURL = "https://archive.org/download/\(identifier)/\(encodedName)"
                let primaryURL = directPrefix.map { "\($0)/\(encodedName)" } ?? redirectURL
                picked.append(
                    OnlineTrack(
                        id: trackId,
                        identifier: identifier,
                        title: cleanTitle,
                        artist: fallbackCreator,
                        durationLabel: durStr,
                        streamURL: primaryURL,
                        fallbackURL: redirectURL,
                        artworkURL: art
                    )
                )
            }
            return picked
        } catch {
            return []
        }
    }

    private nonisolated func formatLengthString(_ raw: String?) -> String {
        guard let raw = raw else { return "Stream" }
        if raw.contains(":") { return raw }
        if let sec = Double(raw), sec.isFinite, sec > 0 {
            let s = Int(sec)
            return String(format: "%d:%02d", s / 60, s % 60)
        }
        return "Stream"
    }

    func downloadOnlineTrack(_ track: OnlineTrack) async {
        guard let url = URL(string: track.streamURL), !downloadingTrackIds.contains(track.id) else { return }
        downloadingTrackIds.insert(track.id)
        defer { downloadingTrackIds.remove(track.id) }

        do {
            let (tempURL, _) = try await URLSession.shared.download(from: url)
            let safeId = track.id.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
            let id = "dl-\(safeId.prefix(48))"
            let destName = "\(id).mp3"
            let destURL = musicDirectoryURL().appendingPathComponent(destName)
            if FileManager.default.fileExists(atPath: destURL.path) {
                try? FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: destURL)

            let asset = AVURLAsset(url: destURL)
            let dur = CMTimeGetSeconds(asset.duration)
            let saved = ImportedTrack(
                id: id,
                title: track.title,
                artist: track.artist,
                fileName: destName,
                duration: dur.isFinite ? dur : 0,
                addedAt: Date().timeIntervalSince1970
            )
            importedTracks.removeAll { $0.id == id }
            importedTracks.insert(saved, at: 0)
            if let data = try? JSONEncoder().encode(importedTracks) {
                UserDefaults.standard.set(data, forKey: kTracks)
            }
            showToast("Saved offline to Library!")
        } catch {
            showToast("Download failed")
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
                    self.streamPlayer?.volume = Float(self.musicLevel * self.safetyCap * ratio)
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
        UIApplication.shared.beginReceivingRemoteControlEvents()
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.isEnabled = true
        rc.pauseCommand.isEnabled = true
        rc.togglePlayPauseCommand.isEnabled = true
        rc.nextTrackCommand.isEnabled = true
        rc.previousTrackCommand.isEnabled = true
        rc.changePlaybackPositionCommand.isEnabled = true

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
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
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

// MARK: - Internet Archive Decodable Models
private struct FlexString: Decodable {
    let firstString: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            firstString = s
        } else if let arr = try? c.decode([String].self), let first = arr.first {
            firstString = first
        } else {
            firstString = ""
        }
    }
}

private struct IASearchResponse: Decodable {
    let response: Body
    struct Body: Decodable {
        let docs: [Doc]
    }
    struct Doc: Decodable {
        let identifier: String
        let title: FlexString?
        let creator: FlexString?
    }
}

private struct IAMetadataResponse: Decodable {
    let server: String?
    let dir: String?
    let files: [IAFile]?
    struct IAFile: Decodable {
        let name: String
        let format: String?
        let title: String?
        let length: String?
        let size: String?
    }
}
