import Foundation

/// Larry's one-liners, grouped by how the meal landed.
/// A picker walks the pool before it repeats a line.
enum LarryQuoteBank {
    static let grudgingProtein = [
        "Huh. Well, I suppose that beats being a little chud.",
        "Fine. That's actual protein. Don't let it go to your head.",
        "Okay, I'll allow it. Don't expect a medal, chud.",
        "I guess your muscles can work with that. Barely.",
        "Hmph. That's real food. Try doing it again.",
        "Well, that's protein. Still not throwing you a parade.",
        "I suppose you earned five minutes off my radar. Don't get used to it.",
        "Okay, you dodged a lecture. This time.",
        "Huh. Not terrible. Don't make me regret saying that.",
        "Fine, that counts. You're still on probation, chud.",
        "Yeah, yeah, there's protein in there. Quit waiting for applause.",
        "I'll give you that one. Grudgingly.",
        "Someone remembered what protein is. Let's see if you remember tomorrow.",
        "I guess I can't complain about that. Don't push your luck.",
    ]

    /// At least 20 g protein, or a snack with 10 g or more and at least 10 g per 100 calories.
    static func isDecentProtein(calories: Double, protein: Double) -> Bool {
        guard protein.isFinite else { return false }
        return protein >= 20 || (protein >= 10 && calories > 0 && protein * 100 >= calories * 10)
    }

    /// Stable choice for views and confirmations that can be redrawn.
    static func grudgingProteinLine(for name: String) -> String {
        let seed = name.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 1_000_003 }
        return grudgingProtein[seed % grudgingProtein.count]
    }

    static func lines(for category: LarryReactionCategory) -> [String] {
        switch category {
        case .great, .good:
            return grudgingProtein
        case .neutral:
            return [
                "I've seen worse decisions.",
                "We'll allow it.",
                "Fine. But I'm watching you.",
                "Not a win. Not a crime.",
                "Logged. The macros shrugged.",
                "Alright. Nobody's crying.",
            ]
        case .questionable:
            return [
                "Interesting strategy, champ.",
                "Bold move. The macros have questions.",
                "That's a lotta calories for not a lotta protein.",
                "We can recover. Don't push it.",
                "Larry's eyebrow just filed a complaint.",
                "Explain that one to tomorrow.",
            ]
        case .bad:
            return [
                "Brother... what are we doing?",
                "Larry did not train you for this.",
                "The macros don't lie. And they're currently screaming.",
                "That one hurt the day.",
                "We're off the plan. Own it and adjust.",
                "I felt that in my headband.",
                LarryDrillSergeant.fatLardLine,
                "You logging that like I won't notice? I noticed.",
            ]
        case .disaster:
            return [
                "GOOD LORD.",
                "Put the fork down, Rocky.",
                "We're gonna need a bigger calorie budget.",
                "The macros just left the chat.",
                "Brother. The budget is on fire.",
                "That's not a snack. That's a sequel.",
                LarryDrillSergeant.fatLardLine,
                "Are you just gonna blow all your gains on booze this weekend? Okay, little buddy!",
            ]
        }
    }
}

struct LarryQuotePicker {
    private var recent: [LarryReactionCategory: [String]] = [:]
    var randomIndex: (Int) -> Int

    init(randomIndex: @escaping (Int) -> Int = { Int.random(in: 0..<$0) }) {
        self.randomIndex = randomIndex
    }

    mutating func pick(for category: LarryReactionCategory) -> String {
        let pool = LarryQuoteBank.lines(for: category)
        guard !pool.isEmpty else { return "Logged." }

        let used = recent[category] ?? []
        let unused = pool.filter { !used.contains($0) }
        let source: [String]
        if unused.isEmpty {
            let last = used.last
            let fresh = pool.filter { $0 != last }
            source = fresh.isEmpty ? pool : fresh
        } else {
            source = unused
        }

        let raw = randomIndex(source.count)
        let index = source.isEmpty ? 0 : ((raw % source.count) + source.count) % source.count
        let choice = source[index]

        if unused.isEmpty {
            recent[category] = [choice]
        } else {
            recent[category] = used + [choice]
        }
        return choice
    }
}

/// Grumpy closers. About one reply in three, and after junk or a heavy plate.
/// The numbers stay in the sentence in front of these. These only roast the meal.
enum LarryDrillSergeant {
    static let fatLardLine = "Tired of being a fat lard? Abs are built in the kitchen, bitch!"

    static let roasts = [
        fatLardLine,
        "Are you just gonna blow all your gains on booze this weekend? Okay, little buddy!",
        "You logging that like I won't notice? I noticed. Abs are built in the kitchen.",
        "That plate is a cry for help. Count it and move.",
        "Hungry is not an emergency. Put the snack down.",
        "You want the mirror to change? Stop feeding the problem.",
        "You wanna stop looking like a chud? EAT YOUR PROTEIN!",
    ]

    static func shouldRoast(junkOrHeavy: Bool, seed: Int) -> Bool {
        junkOrHeavy || seed % 3 == 0
    }

    static func roast(seed: Int) -> String {
        let index = abs(seed) % roasts.count
        return roasts[index]
    }

    static func seed(for name: String) -> Int {
        name.lowercased().unicodeScalars.reduce(0) { $0 + Int($1.value) }
    }

    /// Appended after the calorie sentence. Empty when this reply stays straight.
    static func suffix(for name: String, calories: Double) -> String {
        return suffix(for: name, calories: calories, seasonalRandomIndex: { Int.random(in: 0..<$0) })
    }

    static func suffix(for name: String, calories: Double, seasonalRandomIndex: (Int) -> Int) -> String {
        let lower = name.lowercased()
        let junk = ["pizza", "burger", "fries", "donut", "doughnut", "cake", "candy", "cookie", "ice cream", "soda", "chips", "beer", "wine", "twinkie"]
            .contains { lower.contains($0) }
        let heavy = calories >= 600
        let seed = seed(for: name)
        guard shouldRoast(junkOrHeavy: junk || heavy, seed: seed) else {
            return " Macros don't lie!"
        }
        // Twinkies keep their signature reaction.
        if (junk || heavy) && !lower.contains("twinkie") {
            return " " + SeasonalLarry.mix(roast(seed: seed), randomIndex: seasonalRandomIndex)
        }
        return " " + roast(seed: seed)
    }
}

enum LarryQuoteMemory {
    private static var picker = LarryQuotePicker()
    private static var proteinPicker = LarryQuotePicker()
    private static var proteinSnapshots: [UUID: String] = [:]

    static func pick(for category: LarryReactionCategory) -> String {
        switch category {
        case .great, .good:
            // Keep Larry's reactions to good meals, including grudging protein praise.
            return picker.pick(for: category)
        case .neutral, .questionable, .bad, .disaster:
            return SeasonalLarry.mix(picker.pick(for: category))
        }
    }

    // One rotation shared by every decent protein log.
    static func pickProtein() -> String {
        proteinPicker.pick(for: .great)
    }

    /// The confirmation screen and its audio use the same line for one log.
    static func proteinQuote(for id: UUID) -> String {
        if let existing = proteinSnapshots[id] { return existing }
        if proteinSnapshots.count > 100 { proteinSnapshots.removeAll() }
        let line = pickProtein()
        proteinSnapshots[id] = line
        return line
    }
}
