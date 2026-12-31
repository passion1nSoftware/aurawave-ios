import AVFoundation
import Foundation

struct ScoreNoteEvent {
    let beatOffset: Double
    let midi: Int
    let durationBeats: Double
    let velocity: Double
    let piano: Int // 1 = Left, 2 = Right
}

struct ScoreDefinition {
    let bpm: Double
    let totalBeats: Double
    let a4: Double
    let events: [ScoreNoteEvent]
}

enum MozartScoreCatalog {
    private static let noteMap: [Character: Int] = [
        "C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11
    ]

    private static func midi(_ name: String) -> Int {
        guard let first = name.first, let base = noteMap[first] else { return 60 }
        var idx = name.index(after: name.startIndex)
        var accidental = 0
        if idx < name.endIndex {
            if name[idx] == "#" { accidental = 1; idx = name.index(after: idx) }
            else if name[idx] == "b" { accidental = -1; idx = name.index(after: idx) }
        }
        let octave = Int(name[idx...]) ?? 4
        return base + accidental + (octave + 1) * 12
    }

    static func score(for id: String) -> ScoreDefinition? {
        switch id {
        case "mozart-k448-1": return buildAllegroConSpirito()
        case "mozart-k448-2": return buildAndante()
        case "mozart-k448-3": return buildMoltoAllegro()
        case "spatial-432-glass": return buildSpatial432()
        case "spatial-528-bells": return buildSpatial528()
        default: return nil
        }
    }

    private static func buildAllegroConSpirito() -> ScoreDefinition {
        var ev: [ScoreNoteEvent] = []
        func add(_ t: Double, _ n: String, _ d: Double, _ v: Double, _ p: Int) {
            ev.append(ScoreNoteEvent(beatOffset: t, midi: midi(n), durationBeats: d, velocity: v, piano: p))
        }

        let fanfare: [(Double, String, Double, Double)] = [
            (0.0, "D5", 0.45, 0.85), (0.0, "D4", 0.45, 0.80),
            (0.5, "D5", 0.35, 0.72), (0.5, "D4", 0.35, 0.68),
            (1.0, "D5", 0.85, 0.88), (1.0, "D4", 0.85, 0.80),
            (2.0, "D5", 0.35, 0.74), (2.5, "F#5", 0.35, 0.78), (3.0, "A5", 0.75, 0.88),
            (2.0, "D4", 0.35, 0.70), (2.5, "F#4", 0.35, 0.74), (3.0, "A4", 0.75, 0.82),
            (4.0, "F#5", 0.45, 0.78), (4.5, "D5", 0.45, 0.72), (5.0, "A4", 0.45, 0.70), (5.5, "F#4", 0.45, 0.68),
            (6.0, "D4", 1.40, 0.75), (6.0, "D3", 1.40, 0.82)
        ]
        for (t, n, d, v) in fanfare {
            add(t, n, d, v, 1)
            add(t, n, d, v * 0.92, 2)
        }

        let melody1: [(Double, String, Double, Double)] = [
            (8.0, "A5", 1.2, 0.82), (9.5, "G5", 0.45, 0.70), (10.0, "F#5", 0.45, 0.74), (10.5, "E5", 0.45, 0.70),
            (11.0, "D5", 0.9, 0.76),
            (12.0, "E5", 0.45, 0.72), (12.5, "F#5", 0.45, 0.75), (13.0, "G5", 0.45, 0.78), (13.5, "E5", 0.45, 0.72),
            (14.0, "F#5", 0.9, 0.80), (15.0, "D5", 0.9, 0.74),
            (16.0, "B5", 1.2, 0.84), (17.5, "A5", 0.45, 0.74), (18.0, "G5", 0.45, 0.74), (18.5, "F#5", 0.45, 0.70),
            (19.0, "E5", 0.9, 0.76),
            (20.0, "C#5", 0.45, 0.70), (20.5, "D5", 0.45, 0.74), (21.0, "E5", 0.45, 0.78), (21.5, "C#5", 0.45, 0.72),
            (22.0, "D5", 1.6, 0.82)
        ]
        for (t, n, d, v) in melody1 { add(t, n, d, v, 1) }

        let chords1: [(Double, [String])] = [
            (8, ["D4", "A4", "F#4", "A4"]), (10, ["D4", "A4", "F#4", "A4"]),
            (12, ["A3", "G4", "E4", "G4"]), (14, ["D4", "A4", "F#4", "A4"]),
            (16, ["G3", "G4", "D4", "G4"]), (18, ["A3", "G4", "E4", "G4"]),
            (20, ["A3", "E4", "C#4", "E4"]), (22, ["D4", "A4", "F#4", "A4"])
        ]
        for (start, pat) in chords1 {
            for i in 0..<4 { add(start + Double(i) * 0.5, pat[i % pat.count], 0.45, 0.48, 2) }
            add(start, pat[0].replacingOccurrences(of: "4", with: "3"), 1.8, 0.58, 2)
        }

        let dialogue: [(Double, String, Double, Double, Int)] = [
            (24.0, "A4", 0.45, 0.76, 2), (24.5, "B4", 0.45, 0.72, 2), (25.0, "C#5", 0.45, 0.76, 2), (25.5, "D5", 0.45, 0.80, 2),
            (26.0, "E5", 0.9, 0.84, 2), (27.0, "A4", 0.9, 0.72, 2),
            (28.0, "F#5", 0.25, 0.76, 1), (28.25, "G5", 0.25, 0.74, 1), (28.5, "A5", 0.25, 0.80, 1), (28.75, "F#5", 0.25, 0.74, 1),
            (29.0, "G5", 0.45, 0.78, 1), (29.5, "E5", 0.45, 0.74, 1), (30.0, "F#5", 0.9, 0.82, 1), (31.0, "D5", 0.9, 0.74, 1),
            (28.0, "D3", 1.8, 0.62, 2), (28.0, "D4", 0.9, 0.52, 2), (29.0, "A3", 0.9, 0.50, 2), (30.0, "D4", 1.8, 0.60, 2)
        ]
        for (t, n, d, v, p) in dialogue { add(t, n, d, v, p) }

        let theme2: [(Double, String, Double, Double)] = [
            (32.0, "E5", 1.4, 0.78), (33.5, "C#5", 0.45, 0.72), (34.0, "A4", 0.9, 0.70), (35.0, "B4", 0.9, 0.72),
            (36.0, "C#5", 0.9, 0.76), (37.0, "D5", 0.9, 0.78), (38.0, "B4", 1.7, 0.75),
            (40.0, "F#5", 1.4, 0.80), (41.5, "D5", 0.45, 0.74), (42.0, "B4", 0.9, 0.72), (43.0, "C#5", 0.9, 0.74),
            (44.0, "D5", 0.45, 0.76), (44.5, "E5", 0.45, 0.80), (45.0, "C#5", 0.45, 0.74), (45.5, "A4", 0.45, 0.70),
            (46.0, "A4", 1.8, 0.78)
        ]
        for (t, n, d, v) in theme2 { add(t, n, d, v, 1) }

        let chords2: [(Double, [String])] = [
            (32, ["A3", "E4", "C#4", "E4"]), (34, ["A3", "E4", "C#4", "E4"]),
            (36, ["D4", "A4", "F#4", "A4"]), (38, ["E3", "E4", "B3", "E4"]),
            (40, ["B3", "F#4", "D4", "F#4"]), (42, ["E3", "E4", "G#3", "E4"]),
            (44, ["A3", "E4", "C#4", "E4"]), (46, ["A3", "E4", "A4", "C#5"])
        ]
        for (start, pat) in chords2 {
            for i in 0..<4 { add(start + Double(i) * 0.5, pat[i % pat.count], 0.48, 0.45, 2) }
        }

        let cadence: [(Double, String, Double, Double, Int)] = [
            (48.0, "A5", 0.45, 0.84, 1), (48.5, "G5", 0.45, 0.78, 1), (49.0, "F#5", 0.45, 0.80, 1), (49.5, "E5", 0.45, 0.76, 1),
            (50.0, "D5", 0.45, 0.80, 1), (50.5, "C#5", 0.45, 0.76, 1), (51.0, "B4", 0.45, 0.74, 1), (51.5, "A4", 0.45, 0.72, 1),
            (52.0, "G4", 0.45, 0.74, 1), (52.5, "A4", 0.45, 0.76, 1), (53.0, "F#4", 0.45, 0.74, 1), (53.5, "E4", 0.45, 0.72, 1),
            (54.0, "D4", 1.8, 0.84, 1), (54.0, "F#4", 1.8, 0.72, 1), (54.0, "A4", 1.8, 0.75, 1),
            (48.0, "D3", 1.8, 0.65, 2), (50.0, "G3", 1.8, 0.62, 2), (52.0, "A3", 1.8, 0.65, 2), (54.0, "D3", 1.8, 0.75, 2), (54.0, "D4", 1.8, 0.70, 2)
        ]
        for (t, n, d, v, p) in cadence { add(t, n, d, v, p) }

        return ScoreDefinition(bpm: 124, totalBeats: 56, a4: 440, events: ev)
    }

    private static func buildAndante() -> ScoreDefinition {
        var ev: [ScoreNoteEvent] = []
        func add(_ t: Double, _ n: String, _ d: Double, _ v: Double, _ p: Int) {
            ev.append(ScoreNoteEvent(beatOffset: t, midi: midi(n), durationBeats: d, velocity: v, piano: p))
        }

        let melody: [(Double, String, Double, Double)] = [
            (0.0, "D5", 1.5, 0.70), (1.5, "E5", 0.5, 0.64), (2.0, "D5", 0.9, 0.68),
            (3.0, "B4", 1.4, 0.66), (4.5, "G4", 0.5, 0.60), (5.0, "A4", 0.9, 0.62),
            (6.0, "B4", 0.9, 0.68), (7.0, "C5", 0.9, 0.70), (8.0, "D5", 0.9, 0.72),
            (9.0, "B4", 2.6, 0.68),
            (12.0, "E5", 1.5, 0.74), (13.5, "F#5", 0.5, 0.70), (14.0, "G5", 0.9, 0.76),
            (15.0, "D5", 1.4, 0.70), (16.5, "C5", 0.5, 0.64), (17.0, "B4", 0.9, 0.66),
            (18.0, "A4", 0.9, 0.64), (19.0, "B4", 0.5, 0.62), (19.5, "C5", 0.5, 0.64), (20.0, "A4", 0.9, 0.62),
            (21.0, "G4", 2.7, 0.68)
        ]
        for (t, n, d, v) in melody { add(t, n, d, v, 1) }

        let accomp: [(Double, [String])] = [
            (0, ["G3", "D4", "B4", "D4", "B4", "D4"]),
            (3, ["G3", "D4", "B4", "D4", "B4", "D4"]),
            (6, ["C3", "E4", "G4", "E4", "G4", "E4"]),
            (9, ["G3", "D4", "B4", "D4", "B4", "D4"]),
            (12, ["C3", "E4", "C5", "E4", "C5", "E4"]),
            (15, ["G3", "D4", "B4", "D4", "B4", "D4"]),
            (18, ["D3", "F#4", "C5", "F#4", "C5", "F#4"]),
            (21, ["G3", "D4", "B4", "D4", "G4", "B4"])
        ]
        for (start, pat) in accomp {
            add(start, pat[0], 2.7, 0.50, 2)
            for i in 1..<6 { add(start + Double(i) * 0.5, pat[i], 0.48, 0.38, 2) }
        }
        return ScoreDefinition(bpm: 66, totalBeats: 24, a4: 440, events: ev)
    }

    private static func buildMoltoAllegro() -> ScoreDefinition {
        var ev: [ScoreNoteEvent] = []
        func add(_ t: Double, _ n: String, _ d: Double, _ v: Double, _ p: Int) {
            ev.append(ScoreNoteEvent(beatOffset: t, midi: midi(n), durationBeats: d, velocity: v, piano: p))
        }

        let rondo: [(Double, String, Double, Double, Int)] = [
            (0.0, "A4", 0.35, 0.76, 1), (0.5, "D5", 0.35, 0.80, 1), (1.0, "F#5", 0.35, 0.82, 1), (1.5, "D5", 0.35, 0.76, 1),
            (2.0, "E5", 0.45, 0.78, 1), (2.5, "C#5", 0.45, 0.74, 1), (3.0, "A4", 0.8, 0.76, 1),
            (4.0, "A4", 0.35, 0.74, 2), (4.5, "D5", 0.35, 0.78, 2), (5.0, "F#5", 0.35, 0.80, 2), (5.5, "D5", 0.35, 0.74, 2),
            (6.0, "G5", 0.45, 0.82, 2), (6.5, "E5", 0.45, 0.76, 2), (7.0, "C#5", 0.8, 0.76, 2),
            (8.0, "D5", 0.35, 0.82, 1), (8.5, "E5", 0.35, 0.80, 1), (9.0, "F#5", 0.35, 0.84, 1), (9.5, "G5", 0.35, 0.84, 1),
            (10.0, "A5", 0.45, 0.88, 1), (10.5, "F#5", 0.45, 0.82, 1), (11.0, "D5", 0.8, 0.82, 1),
            (12.0, "E5", 0.45, 0.80, 1), (12.5, "D5", 0.45, 0.76, 1), (13.0, "C#5", 0.45, 0.76, 1), (13.5, "E5", 0.45, 0.78, 1),
            (14.0, "D5", 1.6, 0.86, 1),
            (0.0, "D3", 1.8, 0.58, 2), (2.0, "A3", 1.8, 0.58, 2),
            (8.0, "D3", 1.8, 0.60, 1), (10.0, "D4", 1.8, 0.58, 2),
            (12.0, "A3", 1.8, 0.62, 2), (14.0, "D3", 1.6, 0.72, 2)
        ]
        for (t, n, d, v, p) in rondo { add(t, n, d, v, p) }
        return ScoreDefinition(bpm: 132, totalBeats: 16, a4: 440, events: ev)
    }

    private static func buildSpatial432() -> ScoreDefinition {
        var ev: [ScoreNoteEvent] = []
        let notes = [69, 71, 73, 76, 78, 81]
        for i in 0..<8 {
            let n = notes[(i * 2) % notes.count]
            ev.append(ScoreNoteEvent(beatOffset: Double(i * 2), midi: n, durationBeats: 3.6, velocity: 0.58, piano: (i % 2) + 1))
            if i % 2 == 0 {
                ev.append(ScoreNoteEvent(beatOffset: Double(i * 2), midi: n - 12, durationBeats: 3.8, velocity: 0.42, piano: 2))
            }
        }
        return ScoreDefinition(bpm: 54, totalBeats: 16, a4: 432, events: ev)
    }

    private static func buildSpatial528() -> ScoreDefinition {
        var ev: [ScoreNoteEvent] = []
        let notes = [72, 74, 76, 79, 81, 84]
        for i in 0..<8 {
            let n = notes[(i * 3) % notes.count]
            ev.append(ScoreNoteEvent(beatOffset: Double(i * 2), midi: n, durationBeats: 3.6, velocity: 0.56, piano: (i % 2) + 1))
            if i % 2 == 1 {
                ev.append(ScoreNoteEvent(beatOffset: Double(i * 2), midi: n - 12, durationBeats: 3.8, velocity: 0.40, piano: 1))
            }
        }
        return ScoreDefinition(bpm: 52, totalBeats: 16, a4: 444, events: ev)
    }

    /// Renders a seamless stereo AVAudioPCMBuffer for hardware-looped playback on iOS.
    static func renderLoopBuffer(scoreId: String, sampleRate: Double = 44100) -> AVAudioPCMBuffer? {
        guard let score = score(for: scoreId),
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            return nil
        }

        let secPerBeat = 60.0 / score.bpm
        let loopLenSec = score.totalBeats * secPerBeat
        let totalFrames = Int(ceil(loopLenSec * sampleRate))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames)) else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(totalFrames)
        guard let left = buffer.floatChannelData?[0], let right = buffer.floatChannelData?[1] else {
            return nil
        }
        for i in 0..<totalFrames {
            left[i] = 0
            right[i] = 0
        }

        let twoPi = 2.0 * Double.pi
        for note in score.events {
            let baseStartSec = note.beatOffset * secPerBeat
            let durSec = max(0.18, note.durationBeats * secPerBeat)
            let tailSec = 0.45
            let totalNoteSec = durSec + tailSec
            let freq = score.a4 * pow(2.0, Double(note.midi - 69) / 12.0)
            let pan = note.piano == 1 ? -0.35 : 0.35
            let gainL = Float(sqrt(0.5 * (1.0 - pan)))
            let gainR = Float(sqrt(0.5 * (1.0 + pan)))
            let peak = 0.16 * note.velocity

            let offsetsToRender: [Double] = (baseStartSec + totalNoteSec > loopLenSec)
                ? [baseStartSec, baseStartSec - loopLenSec]
                : [baseStartSec]

            for startSec in offsetsToRender {
                let startFrame = max(0, Int(startSec * sampleRate))
                let endFrame = min(totalFrames, Int((startSec + totalNoteSec) * sampleRate))
                if startFrame >= endFrame { continue }

                for f in startFrame..<endFrame {
                    let localT = Double(f) / sampleRate - startSec
                    if localT < 0 { continue }

                    // ADSR piano-like envelope
                    let env: Double
                    if localT < 0.008 {
                        env = peak * (localT / 0.008)
                    } else if localT < 0.14 {
                        env = peak * (1.0 - 0.58 * ((localT - 0.008) / 0.132))
                    } else {
                        let rem = max(0.0, 1.0 - (localT - 0.14) / max(0.05, totalNoteSec - 0.14))
                        env = peak * 0.42 * rem * rem
                    }

                    // Soft triangle + 2nd harmonic
                    let p1 = (freq * localT).truncatingRemainder(dividingBy: 1.0)
                    let tri = 1.0 - 4.0 * abs(p1 - 0.5)
                    let s2 = sin(twoPi * (freq * 2.0) * localT)
                    let brightness = max(0.25, 1.0 - (localT / totalNoteSec) * 0.65)
                    let sample = Float((tri * brightness + s2 * 0.28 * brightness) * env)

                    left[f] += sample * gainL
                    right[f] += sample * gainR
                }
            }
        }

        // Light stereo delay tap (ambient hall feel) with wrap-around
        let tap1 = Int(0.043 * sampleRate)
        let tap2 = Int(0.089 * sampleRate)
        let dryCopyL = Array(UnsafeBufferPointer(start: left, count: totalFrames))
        let dryCopyR = Array(UnsafeBufferPointer(start: right, count: totalFrames))
        for i in 0..<totalFrames {
            let i1 = (i - tap1 + totalFrames) % totalFrames
            let i2 = (i - tap2 + totalFrames) % totalFrames
            let lVal = dryCopyL[i] + dryCopyR[i1] * 0.18 + dryCopyL[i2] * 0.10
            let rVal = dryCopyR[i] + dryCopyL[i1] * 0.18 + dryCopyR[i2] * 0.10
            // Soft limiter clamp
            left[i] = tanh(lVal)
            right[i] = tanh(rVal)
        }

        return buffer
    }
}
