import Foundation

struct LarryLine: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var trigger: String
    var text: String
    var file: String
    var durationS: Double
    var shouting: Bool

    enum CodingKeys: String, CodingKey {
        case id, trigger, text, file, shouting
        case durationS = "duration_s"
    }
}

enum LarryClipLibrary {
    static func decode(_ data: Data) throws -> [LarryLine] {
        try JSONDecoder().decode([LarryLine].self, from: data)
    }

    static func loadBundled() -> [LarryLine] {
        let url = Bundle.main.url(forResource: "lines", withExtension: "json", subdirectory: "LarryVoice")
            ?? Bundle.main.url(forResource: "lines", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url), let lines = try? decode(data) else { return [] }
        return lines
    }
}

/// Picks a bundled clip. The same id is not played twice in a row.
enum LarryClipSelector {
    static func pick(from lines: [LarryLine], where matches: (LarryLine) -> Bool, avoiding recent: [String]) -> LarryLine? {
        let pool = lines.filter(matches)
        guard !pool.isEmpty else { return nil }
        let last = recent.last
        let fresh = pool.filter { $0.id != last }
        return (fresh.isEmpty ? pool : fresh).first
    }

    static func pick(id: String, from lines: [LarryLine], avoiding recent: [String]) -> LarryLine? {
        pick(from: lines, where: { $0.id == id }, avoiding: recent)
    }

    static func pick(trigger: String, from lines: [LarryLine], avoiding recent: [String]) -> LarryLine? {
        pick(from: lines, where: { $0.trigger == trigger }, avoiding: recent)
    }

    /// Server line ids win when we know them. Otherwise the client picks from the intent.
    static func resolve(lineID: String?, trigger: String, lines: [LarryLine], avoiding recent: [String]) -> LarryLine? {
        if let lineID, lines.contains(where: { $0.id == lineID }) {
            return pick(id: lineID, from: lines, avoiding: recent)
        }
        return pick(trigger: trigger, from: lines, avoiding: recent)
    }

    static func menuTriggerID(for utterance: String) -> String {
        let text = utterance.lowercased()
        if text.contains("breakfast") || text.contains("brunch") { return "menu_breakfast" }
        if text.contains("lunch") { return "menu_lunch" }
        if text.contains("dinner") || text.contains("tonight") { return "menu_dinner" }
        if text.contains("snack") { return "menu_snack" }
        return "menu_generic"
    }
}
