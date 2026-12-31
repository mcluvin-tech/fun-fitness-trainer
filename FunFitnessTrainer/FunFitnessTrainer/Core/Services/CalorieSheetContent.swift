import Foundation

/// Everything the redesigned "Larry explains" Calories sheet shows, derived from the
/// same `GoalCalculator.buildPlan` numbers the rest of the app uses.
struct CalorieSheetContent: Equatable {
    struct Step: Equatable {
        let title: String
        let detail: String
        let value: String
        /// Step 2 shows its adjustment in magenta, like the mockup.
        let accentValue: Bool
    }

    struct MacroShare: Equatable, Identifiable {
        let name: String
        let grams: Int
        let percent: Int
        var id: String { name }
    }

    struct BudgetOption: Equatable, Identifiable {
        /// Calories pulled off the plan number. 0 is "Plan".
        let nudge: Int
        let calories: Int
        let label: String
        let isSelected: Bool
        let isEnabled: Bool
        var id: Int { nudge }
    }

    let speech: String
    let burn: Step
    let adjustment: Step
    let number: Step
    let splitTitle: String
    let macros: [MacroShare]
    let splitNote: String
    let budgetTitle: String
    let budgetSubtitle: String
    let budgetOptions: [BudgetOption]
    /// Set when the saved nudge is not one of the four buttons (older 25 cal slider steps).
    let customNudgeNote: String?
    let footer: String

    var allText: [String] {
        var out = [speech, splitTitle, splitNote, budgetTitle, budgetSubtitle, footer]
        for step in [burn, adjustment, number] {
            out += [step.title, step.detail, step.value]
        }
        if let customNudgeNote { out.append(customNudgeNote) }
        for option in budgetOptions { out += [option.label, grouped(option.calories)] }
        return out
    }

    static let budgetNudges = [0, 100, 200, 300]

    static func make(for settings: UserSettings) -> CalorieSheetContent {
        let plan = GoalCalculator.buildPlan(for: settings)
        let maintenance = Int(plan.maintenanceCalories.rounded())
        let calculated = Int(plan.calculatedCalories.rounded())
        let target = Int(plan.targetCalories.rounded())
        let nudge = Int(plan.calorieNudge.rounded())
        let maxNudge = Int(plan.maxCalorieNudge.rounded())
        let floor = Int(GoalCalculator.dailyCalorieFloor(for: settings).rounded())
        let plannedDelta = Int(plan.dailyCalorieDelta.rounded())
        let actualDelta = calculated - maintenance
        let floorRaised = calculated == floor && maintenance + plannedDelta < floor
        let ceilingCapped = plannedDelta > 0 && actualDelta < plannedDelta

        let imperial = settings.usesImperialUnits
        let weightLb = Int((settings.weightKg * GoalCalculator.kgToLb).rounded())
        let weightBit = imperial ? "\(weightLb) lb" : "\(Int(settings.weightKg.rounded())) kg"
        let activity = settings.activity.displayName.lowercased()
        let hasGoal = settings.goalWeightKg != nil
        let goalLb = Int((settings.effectiveGoalWeightKg * GoalCalculator.kgToLb).rounded())
        let goalBit = imperial ? "\(goalLb) lb" : "\(Int(settings.effectiveGoalWeightKg.rounded())) kg"
        let pace = paceText(abs(plan.weeklyLbChange))

        // Step 1: burn
        let burn = Step(
            title: "Your burn",
            detail: "At \(weightBit) and \(activity), this is what you burn in a day.",
            value: grouped(maintenance),
            accentValue: false
        )

        // Step 2: cut, surplus, or hold
        let adjustment: Step
        if floorRaised && actualDelta >= 0 {
            adjustment = Step(
                title: "Your floor",
                detail: "Your burn sits under the \(grouped(floor)) cal floor, so we bump it up. No starving the machine.",
                value: signed(actualDelta),
                accentValue: true
            )
        } else if plannedDelta < 0 || actualDelta < 0 {
            var detail: String
            if pace == nil {
                detail = "We trim this much to lose weight."
            } else {
                detail = "We trim this much to lose \(pace!) lb a week."
            }
            if floorRaised {
                detail = "The full cut would go under the \(grouped(floor)) cal floor, so we trim only this much."
            } else {
                detail += " No whining."
            }
            adjustment = Step(title: "Your cut", detail: detail, value: signed(actualDelta), accentValue: true)
        } else if plannedDelta > 0 || actualDelta > 0 {
            var detail = pace == nil
                ? "We add this much to help you build."
                : "We add this much to gain \(pace!) lb a week."
            if ceilingCapped {
                detail = "We add this much on top of your burn. That's the most we add."
            } else {
                detail += " Eat up, then lift."
            }
            adjustment = Step(title: "Your surplus", detail: detail, value: signed(actualDelta), accentValue: true)
        } else {
            adjustment = Step(
                title: "Your hold",
                detail: "You're maintaining, so nothing gets trimmed or added. Hold the line.",
                value: "0",
                accentValue: true
            )
        }

        // Step 3: today's number
        var numberDetail = "Eat this today."
        if nudge > 0 {
            numberDetail = "Eat this today. That's \(grouped(calculated)) minus the \(grouped(nudge)) you pulled off."
        }
        if hasGoal, let weeks = plan.weeksToGoal, plan.goalType != .maintain {
            let roundedWeeks = Int(weeks.rounded())
            let span = roundedWeeks < 1 ? "less than a week away" : "about \(roundedWeeks) \(roundedWeeks == 1 ? "week" : "weeks") away"
            numberDetail += " At this pace, \(goalBit) is \(span)."
        } else if !hasGoal {
            numberDetail += " Set a goal weight and I'll show you when you'll get there."
        } else if plan.goalType == .maintain {
            numberDetail += " That's what holds your weight steady."
        }
        if floorRaised || target <= floor {
            numberDetail += " The \(grouped(floor)) cal floor keeps it from going lower."
        }
        let number = Step(title: "Your number", detail: numberDetail, value: grouped(target), accentValue: false)

        // Macro split
        let macros = plan.macros
        let proteinG = Int(macros.proteinG.rounded())
        let carbsG = Int(macros.carbsG.rounded())
        let fatG = Int(macros.fatG.rounded())
        let percents = sharePercents([Double(proteinG) * 4, Double(carbsG) * 4, Double(fatG) * 9])
        let shares = [
            MacroShare(name: "Protein", grams: proteinG, percent: percents[0]),
            MacroShare(name: "Carbs", grams: carbsG, percent: percents[1]),
            MacroShare(name: "Fat", grams: fatG, percent: percents[2]),
        ]
        let diet = plan.dietStyle
        let dietName = diet.displayName
        let splitNote: String
        switch diet {
        case .balanced:
            splitNote = "Balanced only changes this split, not your calorie total. Protein for muscle, carbs for training, fat in moderation."
        case .keto:
            splitNote = "Keto only changes this split, not your calorie total. Carbs stay low, protein stays high, and fat fills the rest."
        case .paleo:
            splitNote = "Paleo only changes this split, not your calorie total. Protein stays high, fat runs higher, and carbs take what's left."
        case .carnivore:
            splitNote = "Carnivore only changes this split, not your calorie total. Protein and fat cover it, and carbs stay at zero."
        }

        // Budget buttons
        let options = budgetNudges.map { option -> BudgetOption in
            BudgetOption(
                nudge: option,
                calories: calculated - option,
                label: option == 0 ? "Plan" : "\u{2212}\(option)",
                isSelected: nudge == option,
                isEnabled: option == 0 || option <= maxNudge
            )
        }
        let budgetSubtitle: String
        if maxNudge < 100 {
            budgetSubtitle = "This target is already on the \(grouped(floor)) cal floor, so it can't go lower."
        } else {
            budgetSubtitle = "Tap a daily budget. I won't let you go below \(grouped(floor)) cal."
        }
        let customNote: String? = (nudge > 0 && !budgetNudges.contains(nudge))
            ? "You're \(grouped(nudge)) cal under plan, at \(grouped(target))."
            : nil

        return CalorieSheetContent(
            speech: "Listen up. Here's where \(grouped(target)) comes from.",
            burn: burn,
            adjustment: adjustment,
            number: number,
            splitTitle: "Your \(dietName) split",
            macros: shares,
            splitNote: splitNote,
            budgetTitle: "Want to eat a little less?",
            budgetSubtitle: budgetSubtitle,
            budgetOptions: options,
            customNudgeNote: customNote,
            footer: "Macros don't lie. People do."
        )
    }

    /// Pace like "1.5" or "1", never with a tilde.
    static func paceText(_ weekly: Double) -> String? {
        guard weekly > 0.05 else { return nil }
        let rounded = (weekly * 10).rounded() / 10
        if abs(rounded - rounded.rounded()) < 0.05 {
            return String(Int(rounded.rounded()))
        }
        return String(format: "%.1f", rounded)
    }

    static func signed(_ value: Int) -> String {
        if value < 0 { return "\u{2212}\(grouped(-value))" }
        if value > 0 { return "+\(grouped(value))" }
        return "0"
    }

    /// Largest remainder rounding so the three shares always add up to 100.
    static func sharePercents(_ energies: [Double]) -> [Int] {
        let total = energies.reduce(0, +)
        guard total > 0 else { return energies.map { _ in 0 } }
        let exact = energies.map { $0 / total * 100 }
        var result = exact.map { Int($0.rounded(.down)) }
        var remaining = 100 - result.reduce(0, +)
        let order = exact.indices.sorted { (exact[$0] - Double(result[$0])) > (exact[$1] - Double(result[$1])) }
        var i = 0
        while remaining > 0 && i < order.count {
            result[order[i]] += 1
            remaining -= 1
            i += 1
        }
        return result
    }
}

func grouped(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "en_US")
    formatter.maximumFractionDigits = 0
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}
