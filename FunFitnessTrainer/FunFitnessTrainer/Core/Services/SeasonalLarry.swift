import Foundation

/// Date aware seasonal one-liners. Uses the device's local time zone.
enum SeasonalLarry {
    enum Period: String, CaseIterable {
        case newYear
        case springBreakPrep
        case valentines
        case springBreak
        case summerBody
        case memorialDay
        case fourthOfJuly
        case summer
        case cuffing
        case halloween
        case thanksgiving
        case leftovers
        case holidays
        case newYearCountdown

        var label: String {
            switch self {
            case .newYear: return "New Year resolutions"
            case .springBreakPrep: return "spring break build-up"
            case .valentines: return "Valentine's Day"
            case .springBreak: return "spring break is here"
            case .summerBody: return "summer body build-up"
            case .memorialDay: return "Memorial Day"
            case .fourthOfJuly: return "Fourth of July"
            case .summer: return "summer is here"
            case .cuffing: return "cuffing season"
            case .halloween: return "Halloween"
            case .thanksgiving: return "Thanksgiving"
            case .leftovers: return "Thanksgiving leftovers"
            case .holidays: return "holidays"
            case .newYearCountdown: return "New Year countdown"
            }
        }
    }

    struct Moment: Equatable {
        let period: Period
        /// The upcoming moment, or the current season once it has arrived.
        let name: String
        let daysUntil: Int
        let month: Int
        let day: Int
        let localDate: String

        var context: [String: Any] {
            [
                "period": period.rawValue,
                "season": period.label,
                "name": name,
                "days_until": daysUntil,
                "local_date": localDate,
            ]
        }
    }

    /// Two out of nine, between one in four and one in five.
    static let rollRange = 9
    static let seasonalRolls = 2

    static func calendar(timeZone: TimeZone = .autoupdatingCurrent) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    static func memorialDay(year: Int, calendar cal: Calendar = SeasonalLarry.calendar()) -> Date {
        let last = date(year, 5, 31, cal)
        let weekday = cal.component(.weekday, from: last) // Sunday = 1, Monday = 2
        let back = (weekday - 2 + 7) % 7
        return cal.date(byAdding: .day, value: -back, to: last) ?? last
    }

    static func thanksgiving(year: Int, calendar cal: Calendar = SeasonalLarry.calendar()) -> Date {
        let first = date(year, 11, 1, cal)
        let weekday = cal.component(.weekday, from: first) // Thursday = 5
        let offset = (5 - weekday + 7) % 7
        return cal.date(byAdding: .day, value: offset + 21, to: first) ?? first
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ cal: Calendar) -> Date {
        let d = cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date(timeIntervalSince1970: 0)
        return cal.startOfDay(for: d)
    }

    static func current(on now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> Moment {
        let cal = calendar(timeZone: timeZone)
        let parts = cal.dateComponents([.year, .month, .day], from: now)
        let year = parts.year ?? 2027
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        let today = cal.startOfDay(for: now)

        func until(_ target: Date) -> Int {
            max(0, cal.dateComponents([.day], from: today, to: cal.startOfDay(for: target)).day ?? 0)
        }
        func days(_ m: Int, _ d: Int) -> Int { until(date(year, m, d, cal)) }

        let memorial = until(memorialDay(year: year, calendar: cal))
        let memorialPassed = today > memorialDay(year: year, calendar: cal)
        let thanks = until(thanksgiving(year: year, calendar: cal))
        let thanksPassed = today > thanksgiving(year: year, calendar: cal)

        let period: Period
        let name: String
        let count: Int

        switch month {
        case 1 where day <= 7:
            period = .newYear
            if day == 1 {
                name = "New Year's Day"; count = 0
            } else {
                name = "spring break"; count = days(3, 1)
            }
        case 1, 2:
            if month == 2 && day >= 8 && day <= 14 {
                period = .valentines; name = "Valentine's Day"; count = days(2, 14)
            } else {
                period = .springBreakPrep; name = "spring break"; count = days(3, 1)
            }
        case 3:
            period = .springBreak; name = "spring break"; count = 0
        case 4, 5, 6:
            if month == 5 && !memorialPassed && memorial <= 10 {
                period = .memorialDay; name = "Memorial Day"; count = memorial
            } else {
                period = .summerBody
                name = "summer"; count = days(7, 1)
            }
        case 7 where day <= 4:
            period = .fourthOfJuly; name = "Fourth of July"; count = days(7, 4)
        case 7, 8:
            period = .summer
            if month == 8 {
                name = "cuffing season"; count = days(9, 1)
            } else {
                name = "summer"; count = 0
            }
        case 9:
            period = .cuffing; name = "cuffing season"; count = days(10, 1)
        case 10 where day <= 20:
            period = .cuffing; name = "cuffing season"; count = 0
        case 10:
            period = .halloween; name = "Halloween"; count = days(10, 31)
        case 11:
            if thanksPassed {
                period = .leftovers; name = "Christmas"; count = days(12, 25)
            } else {
                period = .thanksgiving; name = "Thanksgiving"; count = thanks
            }
        default:
            if day <= 25 {
                period = .holidays; name = "Christmas"; count = days(12, 25)
            } else {
                period = .newYearCountdown; name = "New Year"; count = until(date(year + 1, 1, 1, cal))
            }
        }

        return Moment(
            period: period,
            name: name,
            daysUntil: count,
            month: month,
            day: day,
            localDate: String(format: "%04d-%02d-%02d", year, month, day)
        )
    }

    static func countdown(_ m: Moment) -> String? {
        if m.daysUntil <= 0 { return nil }
        let subject = m.name.prefix(1).uppercased() + m.name.dropFirst()
        if m.daysUntil == 1 {
            return "\(subject) is tomorrow! Don't let the last day turn into a snack marathon."
        }
        if m.daysUntil <= 10 {
            if m.period == .summerBody {
                return "\(m.daysUntil) days till summer, chud. Eat your protein."
            }
            return "\(m.daysUntil) days till \(m.name). Lock in, chud!"
        }
        if m.daysUntil <= 20 {
            return "\(subject) is right around the corner! Don't take the scenic route through the snack aisle."
        }
        let weeks = Int((Double(m.daysUntil) / 7.0).rounded())
        if m.period == .summerBody {
            return "\(weeks) weeks till summer, chud. Eat your protein."
        }
        return "\(weeks) weeks till \(m.name). Let's make them count, brother."
    }

    static func lines(for m: Moment) -> [String] {
        var base: [String]
        switch m.period {
        case .newYear:
            base = [
                "New year, same Larry. Log your breakfast, chud.",
                "Everyone's a gym person this week. Let's see who's still here in February.",
                "Resolution season is here. Skip the speech and eat your protein.",
                "You made a resolution. Great. Now make some chicken and rice.",
                "The gym is packed and the excuses are fresh. Don't be a January quitter.",
            ]
        case .springBreakPrep:
            base = [
                "Spring break is coming, chud. Your abs aren't.",
                "Cabo doesn't care about your feelings. Eat your protein.",
                "Spring break is right around the corner! Start training like you believe me.",
                "Start packing for spring break. Leave the excuses at home.",
                "Cabo photos last forever. That midnight snack doesn't have to.",
            ]
        case .valentines:
            base = [
                "Valentine's Day is for roses, not eating the whole box of chocolates.",
                "Flowers, a nice dinner, and one square of chocolate. I'm being generous.",
                "Share those Valentine's chocolates. Sharing means you put some of them down.",
                "Cupid's aiming at your snack drawer. I'm watching it.",
                "Nothing says romance like splitting a steak and still hitting your protein.",
            ]
        case .springBreak:
            base = [
                "You're on the beach this month. Act like it.",
                "Last call for spring break abs. Put the fork down.",
                "Spring break is here! The beach is fun, and the log still works on vacation.",
                "Enjoy the sunshine, drink some water, and remember those beach tacos count.",
                "Spring break doesn't mean spring break from protein, chud.",
            ]
        case .summerBody:
            base = [
                "Summer is coming. So are the beach photos. Lock in, chud.",
                "Pool party season doesn't care how many calories you forgot to log.",
                "Swap one late night snack for a walk. Summer is on its way.",
                "Your beach towel is ready. Is your meal prep?",
            ]
        case .memorialDay:
            base = [
                "Memorial Day is coming. So is your shirt coming off. Think about that.",
                "Memorial Day cookout incoming. Put some chicken on that grill, brother.",
                "A long weekend is not a three day buffet. Pace yourself at the barbecue.",
                "Memorial Day is right around the corner. Plan your grill plate before the grill plans it for you.",
            ]
        case .fourthOfJuly:
            base = [
                "The Fourth of July is for fireworks, not a fireworks show in your calorie log.",
                "Hot dogs are a choice. Five hot dogs are a lifestyle. Pick one hot dog.",
                "Save the explosions for the fireworks, brother. Go easy on the barbecue.",
                "Red, white, and barbecue is almost here. Grab the grilled chicken and some watermelon.",
            ]
        case .summer:
            base = [
                "It's beach season and you're logging nachos. Bold.",
                "Hot girl summer doesn't mean hot dog summer.",
                "Summer is here! Drink water like you mean it, chud.",
                "The ice cream truck is playing your weakness. Walk away slowly.",
                "Sunny days call for a walk, not a long relationship with the couch.",
            ]
        case .cuffing:
            base = [
                "Cuffing season is coming. Nobody's cuffing a chud.",
                "You want someone to hold this winter? Get a jawline first.",
                "Sweater weather isn't a hiding place, brother.",
                "Pumpkin spice season is upon us. That latte is a dessert in a cozy sweater.",
                "Cuffing season is right around the corner. Lift something heavier than a pumpkin.",
            ]
        case .halloween:
            base = [
                "Halloween candy is coming. You are not one of the trick or treaters, chud.",
                "Buy candy for the kids. Not for you at midnight.",
                "Mini candy bars still count. Yes, even the five you ate while counting them.",
                "The scariest thing this Halloween is your unlogged candy stash.",
                "Wear a costume this Halloween. Don't dress up a donut as dinner.",
            ]
        case .thanksgiving:
            base = [
                "One plate of turkey. ONE. This isn't a buffet audition.",
                "Pie is not a vegetable. I checked.",
                "Thanksgiving is coming. Be grateful for the turkey and suspicious of the gravy.",
                "Stuffing is tasty. That's no reason to stuff yourself, brother.",
                "Take a walk after Thanksgiving dinner. Argue with me while walking.",
            ]
        case .leftovers:
            base = [
                "Thanksgiving leftovers are still food. Log that turkey sandwich.",
                "The fridge is full of leftovers and the holidays are next. Don't graze all week.",
                "Holiday season is right around the corner. Pace yourself, chud.",
                "Leftover turkey counts as protein. The third slice of pie doesn't change that.",
            ]
        case .holidays:
            base = [
                "Santa's the only one allowed to have a belly like that.",
                "Don't wait for January. New Year's resolutions are for chuds.",
                "Christmas is coming. The cookie tin is not your daily planner.",
                "Holiday parties are here. One dessert, then guard your plate from yourself.",
                "Santa keeps a list. I keep a food log. Eat some real food, brother.",
            ]
        case .newYearCountdown:
            base = [
                "New Year's Eve is almost here. Count the cocktails too, not just the seconds.",
                "Finish this year strong. The last few days still count, chud.",
                "Midnight is for champagne and a toast. Not for raiding the whole fridge.",
                "Don't wait for January. New Year's resolutions are for chuds.",
                "A new year is right around the corner. Bring your logged meals with you.",
            ]
        }

        switch m.period {
        case .springBreakPrep:
            if m.daysUntil >= 39 && m.daysUntil <= 45 {
                base.append("Six weeks till spring break and you're eating like it's Thanksgiving.")
            }
        case .summerBody:
            if m.month == 4 {
                base.append("Summer bodies are built in April, not the night before the pool party.")
            }
            if m.month == 6 {
                base.append("The pool is open in June. Your gut shouldn't be.")
                base.append("Summer is right around the corner! Get your beach walks ready.")
            }
        case .valentines:
            if m.daysUntil == 0 {
                base.removeAll { $0.contains("Cupid's aiming") }
                base.append("Happy Valentine's Day. Now put down half those chocolates.")
            }
        case .memorialDay:
            if m.daysUntil == 0 {
                base[0] = "Memorial Day is here. Your cookout plate still has to fit the day, brother."
                base[3] = "Enjoy the Memorial Day cookout. A long weekend off doesn't mean the food log is off."
            }
        case .fourthOfJuly:
            if m.daysUntil == 0 {
                base[3] = "Happy Fourth of July! Grab the grilled chicken and some watermelon, then watch the fireworks."
            }
        case .cuffing:
            if m.month == 10 {
                base[0] = "Cuffing season is here. Nobody's cuffing a chud."
                base[4] = "Halloween is right around the corner, and so is date night. Lift something heavier than a pumpkin."
            }
        case .thanksgiving:
            if m.daysUntil == 0 {
                base[2] = "Happy Thanksgiving. Be grateful for the turkey and suspicious of the gravy."
            }
        case .holidays:
            if m.daysUntil == 0 {
                base[2] = "Merry Christmas! Take one cookie, then step away from the cookie tin."
            }
        case .halloween:
            if m.daysUntil == 0 {
                base[0] = "Happy Halloween, chud. The candy bowl is not your dinner."
            }
        default:
            break
        }
        if let count = countdown(m), !base.contains(count) {
            base.append(count)
        }
        return base
    }

    private static let lock = NSLock()
    private static var lastLine: String?

    static func pick(
        on now: Date = Date(),
        timeZone: TimeZone = .autoupdatingCurrent,
        randomIndex: (Int) -> Int = { Int.random(in: 0..<$0) }
    ) -> String {
        let pool = lines(for: current(on: now, timeZone: timeZone))
        lock.lock()
        let previous = lastLine
        lock.unlock()
        let fresh = pool.filter { $0 != previous }
        let source = fresh.isEmpty ? pool : fresh
        let raw = randomIndex(source.count)
        let choice = source[((raw % source.count) + source.count) % source.count]
        lock.lock()
        lastLine = choice
        lock.unlock()
        return choice
    }

    /// Returns a seasonal line about once in every four to five eligible calls.
    static func mix(
        _ original: @autoclosure () -> String,
        on now: Date = Date(),
        timeZone: TimeZone = .autoupdatingCurrent,
        randomIndex: (Int) -> Int = { Int.random(in: 0..<$0) }
    ) -> String {
        if randomIndex(rollRange) < seasonalRolls {
            return pick(on: now, timeZone: timeZone, randomIndex: randomIndex)
        }
        return original()
    }
}
