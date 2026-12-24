import AVFoundation
import Observation
import SwiftUI

/// Notes à jouer et début de chaque mesure, en secondes au tempo de la partition.
struct VoicePlayback: Decodable, Sendable {
    struct Note: Decodable, Sendable {
        /// Hauteur MIDI : 60 pour le do du milieu.
        let pitch: Int
        let start: Double
        let duration: Double
    }

    let notes: [Note]
    let measures: [Double]
    let duration: Double
}

/// Joue une voix avec un son de piano synthétisé et suit la mesure en cours.
@MainActor
@Observable
final class VoicePlayer {
    static let tempos = [50, 60, 70, 80, 90, 100, 110, 120]

    private(set) var isPlaying = false
    private(set) var isPreparing = false
    private(set) var measure: Int?
    private(set) var tempo = 100
    var error: String?

    @ObservationIgnored private var playback: VoicePlayback?
    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?

    /// Prépare une voix. La mesure en cours et la lecture se poursuivent si une autre voix était chargée.
    func load(_ playback: VoicePlayback, from measure: Int) {
        self.playback = playback
        prepare(at: start(of: self.measure ?? measure), plays: true)
    }

    func setTempo(_ tempo: Int) {
        guard tempo != self.tempo else { return }
        let position = self.position
        self.tempo = tempo
        if playback != nil { prepare(at: position, plays: isPlaying || isPreparing) }
    }

    func play(from measure: Int? = nil) {
        guard let audio, !isPreparing else { return }
        if let measure { audio.currentTime = start(of: measure) / speed }
        do {
            // Le son passe même si l'iPad est en mode silencieux.
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            self.error = error.localizedDescription
            return
        }
        audio.play()
        isPlaying = true
        startClock()
    }

    func pause() {
        audio?.pause()
        isPlaying = false
        clock?.cancel()
    }

    func close() {
        preparation?.cancel()
        clock?.cancel()
        audio?.stop()
        audio = nil
        playback = nil
        measure = nil
        isPlaying = false
        isPreparing = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private var speed: Double { Double(tempo) / 100 }
    private var position: Double { (audio?.currentTime ?? 0) * speed }

    private func start(of measure: Int) -> Double {
        guard let starts = playback?.measures, starts.indices.contains(measure) else { return 0 }
        return starts[measure]
    }

    private func prepare(at position: Double, plays: Bool) {
        guard let playback else { return }
        preparation?.cancel()
        clock?.cancel()
        audio?.stop()
        audio = nil
        isPlaying = false
        isPreparing = true
        let speed = speed
        preparation = Task {
            let sound = await Task.detached(priority: .userInitiated) {
                PianoSynth.render(playback, speed: speed)
            }.value
            guard !Task.isCancelled else { return }
            isPreparing = false
            do {
                let audio = try AVAudioPlayer(data: sound)
                audio.prepareToPlay()
                audio.currentTime = position / speed
                self.audio = audio
                if plays { play() }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func startClock() {
        clock?.cancel()
        clock = Task {
            while !Task.isCancelled {
                guard let audio, let playback else { return }
                if !audio.isPlaying {
                    // Fin du morceau, ou interruption par un appel.
                    isPlaying = false
                    if audio.currentTime == 0 { measure = nil }
                    return
                }
                let now = position + 0.02
                let current = playback.measures.lastIndex { $0 <= now }
                if current != measure { measure = current }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }
}

/// Son de piano calculé note par note : aucune banque de sons à embarquer.
enum PianoSynth {
    private static let sampleRate = 44_100.0
    private static let release = 0.12

    /// Fichier WAV mono de toute la voix.
    static func render(_ playback: VoicePlayback, speed: Double) -> Data {
        let frames = Int((playback.duration / speed + 1) * sampleRate)
        var mix = [Float](repeating: 0, count: max(1, frames))
        var longest: [Int: Double] = [:]
        for note in playback.notes {
            longest[note.pitch] = max(longest[note.pitch] ?? 0, note.duration / speed)
        }
        let strings = longest.reduce(into: [Int: [Float]]()) { sounds, item in
            sounds[item.key] = string(pitch: item.key, duration: item.value + release)
        }

        for note in playback.notes {
            guard let string = strings[note.pitch] else { continue }
            let first = max(0, Int(note.start / speed * sampleRate))
            let held = Int(note.duration / speed * sampleRate)
            let damping = Int(release * sampleRate)
            let count = min(string.count, held + damping, mix.count - first)
            guard count > 0 else { continue }
            for index in 0..<count {
                let damper = index < held ? 1 : 1 - Float(index - held) / Float(damping)
                mix[first + index] += string[index] * damper * damper
            }
        }
        return wav(mix)
    }

    /// Une corde frappée : des partiels légèrement désaccordés, dont les aigus s'éteignent plus vite.
    private static func string(pitch: Int, duration: Double) -> [Float] {
        let frequency = 440 * pow(2, Double(pitch - 69) / 12)
        let count = Int(duration * sampleRate)
        var samples = [Float](repeating: 0, count: count)
        for partial in 1...10 {
            let rank = Double(partial)
            let partialFrequency = rank * frequency * (1 + 0.0004 * rank * rank).squareRoot()
            guard partialFrequency < 9_000 else { break }
            let level = pow(rank, -1.4) * exp(-partialFrequency / 5_000)
            let life = 5.5 * pow(220 / frequency, 0.4) / (1 + 0.45 * (rank - 1))
            // Frappe brève, puis résonance longue : la note tenue reste audible.
            for (share, decay) in [(0.55, life * 0.16), (0.45, life)] {
                let radius = exp(-1 / (decay * sampleRate))
                let angle = 2 * Double.pi * partialFrequency / sampleRate
                let (feedback, damping) = (2 * radius * cos(angle), radius * radius)
                var previous = 0.0
                var current = level * share * sin(angle)
                samples.withUnsafeMutableBufferPointer { buffer in
                    for index in 0..<count {
                        buffer[index] += Float(previous)
                        (previous, current) = (current, feedback * current - damping * previous)
                    }
                }
            }
        }
        // Le marteau : une attaque de 3 ms, sans claquement.
        let attack = min(count, Int(0.003 * sampleRate))
        for index in 0..<attack { samples[index] *= Float(index) / Float(attack) }
        return samples
    }

    private static func wav(_ samples: [Float]) -> Data {
        let peak = samples.reduce(Float(0.001)) { max($0, abs($1)) }
        let pcm = samples.map { Int16($0 / peak * 28_000).littleEndian }
        let size = UInt32(pcm.count * 2)

        var data = Data()
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + size)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate) * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(size)
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}

/// Commandes d'écoute, posées au bas de la partition.
struct PlayerBar: View {
    let player: VoicePlayer
    let voiceName: String
    let measureNumber: String?
    let onPlay: () -> Void
    let onRestart: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            Button("Revenir au début", systemImage: "backward.end.fill", action: onRestart)
                .disabled(player.isPreparing)
            Button(
                player.isPlaying ? "Pause" : "Lire",
                systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                action: player.isPlaying ? player.pause : onPlay
            )
            .font(.title2)
            .frame(width: 32)
            .opacity(player.isPreparing ? 0 : 1)
            .disabled(player.isPreparing)
            .overlay {
                if player.isPreparing { ProgressView() }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(voiceName).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(measureNumber.map { "Mesure \($0)" } ?? "Touche une mesure pour partir de là")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .frame(minWidth: 210, alignment: .leading)
            Menu {
                Picker("Tempo", selection: Binding(get: { player.tempo }, set: { player.setTempo($0) })) {
                    ForEach(VoicePlayer.tempos.reversed(), id: \.self) { Text("\($0) %").tag($0) }
                }
            } label: {
                Label("\(player.tempo) %", systemImage: "metronome")
                    .labelStyle(.titleAndIcon)
                    .monospacedDigit()
            }
            .accessibilityLabel("Tempo, \(player.tempo) %")
            Button("Fermer l’écoute", systemImage: "xmark", action: onClose)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 20)
    }
}
