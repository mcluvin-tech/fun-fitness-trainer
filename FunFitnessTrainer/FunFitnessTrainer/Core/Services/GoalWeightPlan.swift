import Foundation

/// Pure goal-weight math so the Today card and the once-a-day popup stay testable.
struct GoalWeightSnapshot: Equatable {
    var currentKg: Double
    var goalKg: Double
    var startKg: Double
    var eventName: String?
    var targetDate: Date?
    var usesImperial: Bool

    var displayCurrent: Int { GoalWeightMath.display(currentKg, imperial: usesImperial) }
    var displayGoal: Int { GoalWeightMath.display(goalKg, imperial: usesImperial) }
    var displayToGo: Int { GoalWeightMath.toGo(currentKg: currentKg, goalKg: goalKg, imperial: usesImperial) }
    var progress: Double { GoalWeightMath.progress(startKg: startKg, currentKg: currentKg, goalKg: goalKg) }
    var unitLabel: String { usesImperial ? "lb" : "kg" }
}

enum GoalWeightMath {
    static func pounds(fromKg kg: Double) -> Double { kg * 2.2046226218 }
    static func kilograms(fromLb lb: Double) -> Double { lb / 2.2046226218 }

    static func display(_ kg: Double, imperial: Bool) -> Int {
        let value = imperial ? pounds(fromKg: kg) : kg
        return Int(value.rounded())
    }

    static func toGo(currentKg: Double, goalKg: Double, imperial: Bool) -> Int {
        abs(display(currentKg, imperial: imperial) - display(goalKg, imperial: imperial))
    }

    /// 0 at the starting weight, 1 when current has reached the goal.
    static func progress(startKg: Double, currentKg: Double, goalKg: Double) -> Double {
        let span = goalKg - startKg
        guard abs(span) > 0.05 else { return currentKg == goalKg ? 1 : 0 }
        let raw = (currentKg - startKg) / span
        return min(1, max(0, raw))
    }

    static func daysUntil(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: now)
        let end = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    static func countdown(eventName: String?, days: Int) -> String {
        let name = eventName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = (name?.isEmpty == false) ? name! : "Goal day"
        if days > 1 { return "\(label) in \(days) days" }
        if days == 1 { return "\(label) in 1 day" }
        if days == 0 { return "\(label) is today" }
        return "\(label) was \(abs(days)) days ago"
    }
}

/// Dial, ruler, and plan numbers for the goal setup sheet. No UI, so tests can drive it.
enum GoalWeightSetupMath {
    static func snap(_ value: Double, step: Double = 0.5, lower: Double = 50, upper: Double = 500) -> Double {
        guard step > 0 else { return min(max(value, lower), upper) }
        let clamped = min(max(value, lower), upper)
        let snapped = (clamped / step).rounded() * step
        return min(max(snapped, lower), upper)
    }

    enum GapDirection: Equatable {
        case lose
        case gain
        case hold
    }

    static func direction(current: Double, goal: Double) -> GapDirection {
        if goal < current - 0.05 { return .lose }
        if goal > current + 0.05 { return .gain }
        return .hold
    }

    static func gapLabel(current: Double, goal: Double, unit: String) -> String {
        switch direction(current: current, goal: goal) {
        case .hold:
            return "Holding steady"
        case .lose, .gain:
            let amount = abs(goal - current)
            let shown = amount >= 10 ? String(Int(amount.rounded())) : String(format: "%.1f", amount)
            let verb = direction(current: current, goal: goal) == .lose ? "lose" : "gain"
            return "\(shown) \(unit) to \(verb)"
        }
    }

    static func weeks(days: Int) -> Double {
        Double(max(days, 0)) / 7
    }

    /// Absolute change per week. Zero when the date is today or in the past.
    static func pacePerWeek(current: Double, goal: Double, days: Int) -> Double {
        guard days > 0 else { return 0 }
        let span = weeks(days: days)
        guard span > 0 else { return 0 }
        return abs(goal - current) / span
    }

    /// Loss faster than 2 per week, or gain faster than 1, is a hard pace.
    static func isAggressive(pacePerWeek: Double, losing: Bool) -> Bool {
        losing ? pacePerWeek > 2 : pacePerWeek > 1
    }

    static func roast(goalAmount: String, eventName: String?) -> String {
        let event = eventName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if event.isEmpty {
            return "\(goalAmount)? Pick a date, then stop negotiating with the fridge, little buddy."
        }
        return "\(goalAmount) by \(event)? Pick your date, then stop negotiating with the fridge, little buddy."
    }
}

/// The goal popup shows at most once per local day, and never on top of another Larry reaction.
enum GoalPopupGate {
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func shouldPresent(
        now: Date,
        lastShownDay: String?,
        hasGoal: Bool,
        otherReactionVisible: Bool,
        calendar: Calendar = .current
    ) -> Bool {
        guard hasGoal, !otherReactionVisible else { return false }
        return lastShownDay != dayKey(now, calendar: calendar)
    }
}
