import Foundation
import SwiftUI

// MARK: - Pack hybrid models

enum PackReactionKind: String, CaseIterable, Codable, Identifiable {
    case flex, chud, fire

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .flex: return "\u{1F4AA}"
        case .chud: return "\u{1F921}"
        case .fire: return "\u{1F525}"
        }
    }

    var symbol: String {
        switch self {
        case .flex: return "figure.strengthtraining.traditional"
        case .chud: return "face.smiling"
        case .fire: return "flame.fill"
        }
    }

    var tint: Color {
        switch self {
        case .flex: return Color(red: 1, green: 0.72, blue: 0.25)
        case .chud: return Color(red: 1, green: 0.45, blue: 0.55)
        case .fire: return Color(red: 1, green: 0.55, blue: 0.15)
        }
    }

    var title: String {
        switch self {
        case .flex: return "Flex"
        case .chud: return "Chud"
        case .fire: return "Fire"
        }
    }
}

struct PackMemberSummary: Identifiable, Equatable {
    let id: String
    let name: String
    let isYou: Bool
}

struct PackLeaderboardEntry: Identifiable, Equatable {
    let id: String
    let name: String
    let isYou: Bool
    let proteinG: Double
    /// Nil when that member's protein goal is not shared yet.
    let proteinPct: Int?
    let streakDays: Int
}

struct PackReactionSummary: Equatable {
    var counts: [PackReactionKind: Int] = [:]
    var mine: Set<PackReactionKind> = []

    func count(_ kind: PackReactionKind) -> Int { counts[kind] ?? 0 }
}

/// A recent pack meal, with its reactions.
struct PackEatPost: Identifiable, Equatable {
    let id: UUID
    let memberName: String
    let mealName: String
    let calories: Int
    let proteinG: Int
    let loggedAt: Date
    let isYou: Bool
    /// False for sample posts and local-only rows, which cannot take real reactions.
    let canReact: Bool
}

struct PackStanding: Identifiable, Equatable {
    let entry: PackLeaderboardEntry
    /// 1-based competition rank. Ties share a rank.
    let rank: Int
    var id: String { entry.id }
}

enum PackShowdownMath {
    /// Sort by percent of protein goal (members without a goal go last, by grams), then name.
    static func standings(_ entries: [PackLeaderboardEntry]) -> [PackStanding] {
        let sorted = entries.sorted { a, b in
            switch (a.proteinPct, b.proteinPct) {
            case let (x?, y?) where x != y: return x > y
            case (nil, _?): return false
            case (_?, nil): return true
            default:
                if a.proteinG != b.proteinG { return a.proteinG > b.proteinG }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
        var result: [PackStanding] = []
        for (index, entry) in sorted.enumerated() {
            if let previous = result.last, tied(previous.entry, entry) {
                result.append(PackStanding(entry: entry, rank: previous.rank))
            } else {
                result.append(PackStanding(entry: entry, rank: index + 1))
            }
        }
        return result
    }

    static func tied(_ a: PackLeaderboardEntry, _ b: PackLeaderboardEntry) -> Bool {
        if a.proteinPct != b.proteinPct { return false }
        if a.proteinPct == nil { return a.proteinG == b.proteinG }
        return true
    }

    /// Top 3 for the podium, in rank order.
    static func podium(_ standings: [PackStanding]) -> [PackStanding] {
        Array(standings.prefix(3))
    }

    /// Days counted toward this week's protein goal: Monday through today, 1 to 7.
    static func daysElapsedThisWeek(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let start = PackInterestingPostBuilder.startOfWeek(now)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: now)).day ?? 0
        return min(max(days + 1, 1), 7)
    }

    static func percentText(_ pct: Int?) -> String {
        guard let pct else { return "No goal" }
        return "\(pct.formatted(.number.grouping(.automatic)))%"
    }

    static func streakText(_ days: Int) -> String {
        "\(days) day streak"
    }

    /// Larry's callout under the podium. Nil when there is nobody to race.
    static func callout(for standings: [PackStanding]) -> String? {
        guard standings.count >= 2 else {
            return standings.isEmpty ? nil : "It's just you in the pack so far. Invite a friend and start the showdown."
        }
        let lowestRank = standings.map(\.rank).max() ?? 1
        let last = standings.filter { $0.rank == lowestRank }
        if last.count == standings.count {
            return "Dead tie across the pack. Somebody log some protein and break it."
        }
        if last.count > 1 {
            let names = listNames(last.map { $0.entry.isYou ? "You" : $0.entry.name })
            return "\(names) are tied for last place. Protein doesn't log itself. Move it!"
        }
        let member = last[0].entry
        if member.isYou {
            return "You're in last place. Burgers aren't a training plan. Move it!"
        }
        return "\(member.name), you're in last place. Burgers aren't a training plan. Move it!"
    }

    static func listNames(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
    }

    static func inviteMessage(code: String) -> String {
        "Join my pack on \(LarryMcQuade.appName)! Use code \(code) in The Pack, or open \(inviteLink(code: code))"
    }

    static func inviteLink(code: String) -> String {
        "funfitnesstrainer://pack?code=\(code)"
    }
}

/// Sample pack shown while signed out, clearly labeled as a preview.
enum PackSampleData {
    static let members: [PackMemberSummary] = [
        PackMemberSummary(id: "jake", name: "Jake", isYou: false),
        PackMemberSummary(id: "maria", name: "Maria", isYou: false),
        PackMemberSummary(id: "chris", name: "Chris", isYou: false),
    ]

    static let leaderboard: [PackLeaderboardEntry] = [
        PackLeaderboardEntry(id: "chris", name: "Chris", isYou: false, proteinG: 903, proteinPct: 86, streakDays: 6),
        PackLeaderboardEntry(id: "maria", name: "Maria", isYou: false, proteinG: 651, proteinPct: 62, streakDays: 4),
        PackLeaderboardEntry(id: "jake", name: "Jake", isYou: false, proteinG: 294, proteinPct: 28, streakDays: 0),
    ]

    static func posts(now: Date = Date(), calendar: Calendar = .current) -> [PackEatPost] {
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        }
        return [
            PackEatPost(id: UUID(uuidString: "00000000-0000-0000-0000-00000000A001")!, memberName: "Jake", mealName: "3 Big Macs", calories: 1770, proteinG: 75, loggedAt: at(10, 38), isYou: false, canReact: false),
            PackEatPost(id: UUID(uuidString: "00000000-0000-0000-0000-00000000A002")!, memberName: "Maria", mealName: "8 eggs", calories: 560, proteinG: 48, loggedAt: at(10, 14), isYou: false, canReact: false),
            PackEatPost(id: UUID(uuidString: "00000000-0000-0000-0000-00000000A003")!, memberName: "Chris", mealName: "4 cups of ground beef", calories: 1356, proteinG: 136, loggedAt: at(9, 41), isYou: false, canReact: false),
        ]
    }

    static let reactions: [UUID: PackReactionSummary] = [
        UUID(uuidString: "00000000-0000-0000-0000-00000000A001")!: PackReactionSummary(counts: [.flex: 1, .chud: 3, .fire: 0]),
        UUID(uuidString: "00000000-0000-0000-0000-00000000A002")!: PackReactionSummary(counts: [.flex: 2, .chud: 0, .fire: 1]),
        UUID(uuidString: "00000000-0000-0000-0000-00000000A003")!: PackReactionSummary(counts: [.flex: 3, .chud: 0, .fire: 2]),
    ]

    static let code = "GAINS7"
}
