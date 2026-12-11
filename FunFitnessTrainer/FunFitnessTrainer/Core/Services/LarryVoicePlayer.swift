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
