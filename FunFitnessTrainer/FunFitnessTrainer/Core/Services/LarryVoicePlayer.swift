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

/// Speaks the model reply in voice chat. Catchphrase clips wait until this finishes.
@MainActor
final class LarryReplySpeaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = LarryReplySpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private var closer: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func stop() {
        closer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    func speak(_ text: String, then closer: (() -> Void)? = nil) {
        stop()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            closer?()
            return
        }
        guard !LarryVoicePlayer.shared.isMuted, !LarryMicGate.isLive else { return }
        self.closer = closer
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
        }
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.pitchMultiplier = 0.92
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            let next = self.closer
            self.closer = nil
            next?()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.closer = nil
        }
    }
}
