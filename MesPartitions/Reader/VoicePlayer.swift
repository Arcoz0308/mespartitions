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

/// Joue une voix avec un piano échantillonné et suit la mesure en cours.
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
    /// Demande en cours de préparation : le son n'existe pas encore, sa position non plus.
    @ObservationIgnored private var pending: (position: Double, plays: Bool)?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?

    /// Prépare une voix. La mesure en cours et la lecture se poursuivent si une autre voix était chargée.
    func load(_ playback: VoicePlayback, from measure: Int) {
        self.playback = playback
        prepare(at: start(of: self.measure ?? measure), plays: true)
    }

    func setTempo(_ tempo: Int) {
        guard tempo != self.tempo else { return }
        let (position, plays) = pending ?? (self.position, isPlaying)
        self.tempo = tempo
        if playback != nil { prepare(at: position, plays: plays) }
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
        pending = nil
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
        pending = (position, plays)
        let speed = speed
        preparation = Task {
            let sound = await Task.detached(priority: .userInitiated) {
                Result { try SampledPiano.render(playback, speed: speed) }
            }.value
            guard !Task.isCancelled else { return }
            isPreparing = false
            pending = nil
            do {
                let audio = try AVAudioPlayer(data: sound.get())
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

/// Piano échantillonné : une note enregistrée tous les trois demi-tons, transposée pour les voisines.
enum SampledPiano {
    private static let sampleRate = 44_100.0
    private static let release = 0.18
    private static let names = ["C": 0, "Ds": 3, "Fs": 6, "A": 9]

    /// Fichier WAV mono de toute la voix.
    static func render(_ playback: VoicePlayback, speed: Double) throws -> Data {
        let recordings = try recordings()
        var longest: [Int: Double] = [:]
        for note in playback.notes {
            longest[note.pitch] = max(longest[note.pitch] ?? 0, note.duration / speed)
        }
        let strings = try longest.reduce(into: [Int: [Float]]()) { sounds, item in
            let nearest = recordings.min { abs($0.pitch - item.key) < abs($1.pitch - item.key) }
            guard let nearest else { throw CocoaError(.fileNoSuchFile) }
            sounds[item.key] = try string(
                from: nearest.url, transposedBy: item.key - nearest.pitch, duration: item.value + release
            )
        }

        var mix = [Float](repeating: 0, count: Int((playback.duration / speed + 1) * sampleRate))
        let damping = Int(release * sampleRate)
        for note in playback.notes {
            guard let string = strings[note.pitch] else { continue }
            let first = max(0, Int(note.start / speed * sampleRate))
            let held = Int(note.duration / speed * sampleRate)
            let count = min(string.count, held + damping, mix.count - first)
            guard count > 0 else { continue }
            for index in 0..<count {
                let damper = index < held ? 1 : 1 - Float(index - held) / Float(damping)
                mix[first + index] += string[index] * damper * damper
            }
        }
        return wav(mix)
    }

    /// Les fichiers portent le nom de leur note : `Ds3.mp3` pour le ré dièse 3.
    private static func recordings() throws -> [(pitch: Int, url: URL)] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "mp3", subdirectory: "Piano") ?? []
        let recordings = urls.compactMap { url -> (pitch: Int, url: URL)? in
            let name = url.deletingPathExtension().lastPathComponent
            guard let octave = name.last?.wholeNumberValue, let step = names[String(name.dropLast())] else { return nil }
            return (12 * (octave + 1) + step, url)
        }
        guard !recordings.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        return recordings
    }

    private static func string(from url: URL, transposedBy steps: Int, duration: Double) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let ratio = pow(2, Double(steps) / 12) * format.sampleRate / sampleRate
        // Un peu plus que nécessaire : l'enregistrement commence par un court silence.
        let wanted = min(Double(file.length), (max(duration, 0.5) * ratio + 0.2) * format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(wanted)) else {
            throw CocoaError(.fileReadUnknown)
        }
        try file.read(into: buffer, frameCount: AVAudioFrameCount(wanted))
        guard let channels = buffer.floatChannelData else { throw CocoaError(.fileReadUnknown) }
        let source = (0..<Int(buffer.frameLength)).map { frame in
            (0..<Int(format.channelCount)).reduce(Float(0)) { $0 + channels[$1][frame] }
        }

        let peak = source.reduce(Float(0)) { max($0, abs($1)) }
        let onset = source.firstIndex { abs($0) > peak * 0.05 } ?? 0
        let attack = Int(0.003 * sampleRate)
        let start = max(0, onset - attack)
        // Les notes n'ont pas été enregistrées au même niveau : on égalise leur première demi-seconde.
        let body = source[start..<min(source.count, start + Int(0.5 * format.sampleRate))]
        let level = (body.reduce(Float(0)) { $0 + $1 * $1 } / Float(max(1, body.count))).squareRoot()
        let gain = level > 0 ? 0.1 / level : 0

        let count = min(Int(duration * sampleRate), max(0, Int(Double(source.count - start - 1) / ratio)))
        return (0..<count).map { index in
            let place = Double(start) + Double(index) * ratio
            let before = Int(place)
            let sample = source[before] + (source[before + 1] - source[before]) * Float(place - Double(before))
            return sample * gain * min(1, Float(index) / Float(attack))
        }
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
