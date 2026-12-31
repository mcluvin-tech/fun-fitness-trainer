import AVFoundation
import Combine
import Foundation
import os

/// Mic ownership, readable from the recognition queue and from the main actor.
enum LarryMicGate {
    private static let state = OSAllocatedUnfairLock(initialState: false)

    static var isLive: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { current in current = newValue } }
    }
}

/// Plays bundled Larry clips. Never talks over the mic, and stays quiet when muted.
@MainActor
final class LarryVoicePlayer: ObservableObject {
    static let shared = LarryVoicePlayer()
    private static let muteKey = "larryVoiceMuted"

    @Published private(set) var current: LarryLine?
    @Published private(set) var isPlaying = false
    @Published var isMuted: Bool {
        didSet { UserDefaults.standard.set(isMuted, forKey: LarryVoicePlayer.muteKey) }
    }

    private var player: AVAudioPlayer?
    private var recentIDs: [String] = []
    private var lines: [LarryLine] = []

    init() {
        isMuted = UserDefaults.standard.bool(forKey: LarryVoicePlayer.muteKey)
        lines = LarryClipLibrary.loadBundled()
    }

    func stop() {
        player?.stop()
        player = nil
        isPlaying = false
    }

    @discardableResult
    func play(line: LarryLine?) -> LarryLine? {
        guard let line else { return nil }
        guard !isMuted, !LarryMicGate.isLive else {
            current = line
            isPlaying = false
            remember(line.id)
            return line
        }
        stop()
        guard let url = url(for: line) else {
            current = line
            remember(line.id)
            return line
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
            try session.setActive(true)
            let audio = try AVAudioPlayer(contentsOf: url)
            audio.prepareToPlay()
            player = audio
            current = line
            isPlaying = audio.play()
            remember(line.id)
            return line
        } catch {
            current = line
            isPlaying = false
            remember(line.id)
            return line
        }
    }

    @discardableResult
    func play(trigger: String) -> LarryLine? {
        play(line: LarryClipSelector.pick(trigger: trigger, from: lines, avoiding: recentIDs))
    }

    @discardableResult
    func playResolved(lineID: String?, trigger: String) -> LarryLine? {
        play(line: LarryClipSelector.resolve(lineID: lineID, trigger: trigger, lines: lines, avoiding: recentIDs))
    }

    @discardableResult
    func playMenu(for utterance: String, lineID: String?) -> LarryLine? {
        let fallback = LarryClipSelector.menuTriggerID(for: utterance)
        if let lineID, lines.contains(where: { $0.id == lineID }) {
            return playResolved(lineID: lineID, trigger: "menu_intro")
        }
        return playResolved(lineID: fallback, trigger: "menu_intro")
    }

    private func url(for line: LarryLine) -> URL? {
        let name = (line.file as NSString).deletingPathExtension
        return Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "LarryVoice")
            ?? Bundle.main.url(forResource: name, withExtension: "mp3")
    }

    private func remember(_ id: String) {
        recentIDs.append(id)
        if recentIDs.count > 8 { recentIDs.removeFirst(recentIDs.count - 8) }
    }
}


/// Voice chat audio policy. The model reply is the answer. A catchphrase is only a closer.
enum LarryReplyAudioPlan {
    static func speaksModelReply(fromVoice: Bool) -> Bool {
        fromVoice
    }

    /// A canned clip must never be the only thing Larry says in voice chat.
    static let catchphraseReplacesAnswer = false
}

/// Decides whether a model reply is nothing but a canned Larry line.
enum LarryAnswerGuard {
    static let cannedLines = [
        "bow to your sensei, little buddy... i said bow to your sensei, you little bitch!",
        "bow to your sensei, little buddy. abs are built in the kitchen!",
        "bow to your sensei, you little bitch",
        "bow to your sensei",
        "okay, little buddy!",
        "abs are built in the kitchen, bitch!",
        "macros don't lie, people do!",
        "tired of being a fat lard?",
        "tired of being a fat lard? abs are built in the kitchen, bitch!",
    ]

    static func normalized(_ text: String) -> String {
        let lowered = text.lowercased()
        let kept = lowered.map { ch -> Character in
            if ch.isLetter || ch.isNumber || ch == "'" { return ch }
            return " "
        }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    static func isCannedOnly(_ text: String) -> Bool {
        var rest = normalized(text)
        guard !rest.isEmpty else { return false }
        let phrases = cannedLines.map(normalized).sorted { $0.count > $1.count }
        var stripped = false
        var changed = true
        while changed {
            changed = false
            for phrase in phrases where !phrase.isEmpty {
                if rest.contains(phrase) {
                    rest = rest.replacingOccurrences(of: phrase, with: " ")
                    rest = rest.split(separator: " ").joined(separator: " ")
                    stripped = true
                    changed = true
                }
            }
        }
        return stripped && rest.isEmpty
    }

    static func looksLikeFoodTemptation(_ user: String) -> Bool {
        let text = user.lowercased()
        let cues = [
            "blizzard", "thinking about", "thinking of", "should i", "what do we think",
            "what should i do", "want to have", "wanted to have", "wanna have",
            "gonna have", "going to have", "can i eat", "can i have", "should i eat",
            "should i have",
        ]
        return cues.contains { text.contains($0) }
    }

    static func rescuedReply(
        reply: String,
        user: String,
        caloriesLeft: Int?,
        proteinLeft: Int?
    ) -> String {
        guard isCannedOnly(reply) else { return reply }
        if looksLikeFoodTemptation(user) {
            let food = user.lowercased().contains("blizzard") ? "Blizzard" : "that"
            var parts = ["Eat that \(food) and I'm gonna have to call you a chud."]
            if let caloriesLeft, let proteinLeft {
                parts.append("You've got \(caloriesLeft) left and \(proteinLeft)g of protein to hit.")
            } else if let caloriesLeft {
                parts.append("You've got \(caloriesLeft) calories left.")
            }
            parts.append("Get a protein shake instead, or a mini if you must.")
            return parts.joined(separator: " ")
        }
        return "Straight answer: I heard the question, and a catchphrase is not the answer. Ask me once more and I'll give you the call."
    }
}

/// Voice chat playback order. Larry's Inferno audio comes first. A catchphrase is only a closer.
/// The iOS system voice is never used.
enum LarryVoicePlaybackPlan {
    static let timeoutSeconds: TimeInterval = 8
    static let usesSystemVoice = false
    static let fallbackClipID = "sig_buddy"
    static let functionName = "larry-voice"
    static let maxCharacters = 500

    enum Outcome: Equatable {
        case infernoAudio
        case bundledFallback
        case silent
    }

    static func outcome(fromVoice: Bool, muted: Bool, infernoReady: Bool) -> Outcome {
        guard fromVoice, !muted else { return .silent }
        return infernoReady ? .infernoAudio : .bundledFallback
    }

    /// Catchphrase clips may follow the Inferno reply. They never play instead of it,
    /// and they do not stack on top of the fallback clip.
    static func playsCatchphraseCloser(after outcome: Outcome) -> Bool {
        outcome == .infernoAudio
    }
}

/// Plays the trainer-chat reply in Larry's Inferno voice, fetched from larry-voice.
/// If that audio is missing or slower than 8 seconds, a short bundled clip plays instead.
@MainActor
final class LarryReplySpeaker: NSObject, AVAudioPlayerDelegate {
    static let shared = LarryReplySpeaker()
    private var player: AVAudioPlayer?
    private var closer: (() -> Void)?
    private var generation = 0
    private var task: Task<Void, Never>?

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        closer = nil
        player?.stop()
        player = nil
    }

    func speak(_ text: String, then closer: (() -> Void)? = nil) {
        stop()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            closer?()
            return
        }
        guard !LarryVoicePlayer.shared.isMuted, !LarryMicGate.isLive else { return }
        let gen = generation
        self.closer = closer
        task = Task { [weak self] in
            let audio = await LarryInfernoSpeech.fetch(trimmed)
            guard let self, gen == self.generation else { return }
            if let audio, self.play(audio) {
                return
            }
            LarryVoicePlayer.shared.playResolved(
                lineID: LarryVoicePlaybackPlan.fallbackClipID,
                trigger: "catchphrase"
            )
            self.closer = nil
        }
    }

    private func play(_ data: Data) -> Bool {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            let audio = try AVAudioPlayer(data: data)
            audio.delegate = self
            audio.prepareToPlay()
            player = audio
            return audio.play()
        } catch {
            return false
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            let next = self.closer
            self.closer = nil
            self.player = nil
            next?()
        }
    }
}

enum LarryInfernoSpeech {
    static func fetch(_ text: String) async -> Data? {
        let clipped = String(text.prefix(LarryVoicePlaybackPlan.maxCharacters))
        do {
            let data = try await SupabaseService.shared.invokeFunction(
                name: LarryVoicePlaybackPlan.functionName,
                body: ["text": clipped],
                timeout: LarryVoicePlaybackPlan.timeoutSeconds,
                retries: 0
            )
            guard data.count > 200 else { return nil }
            if data.first == UInt8(ascii: "{") { return nil }
            return data
        } catch {
            return nil
        }
    }
}
