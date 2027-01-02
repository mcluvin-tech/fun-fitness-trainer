import XCTest
@testable import FunFitnessTrainer

final class SeasonalLarryTests: XCTestCase {
    private let la = TimeZone(identifier: "America/Los_Angeles")!

    private func at(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, zone: TimeZone? = nil) -> Date {
        let cal = SeasonalLarry.calendar(timeZone: zone ?? la)
        return cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func moment(_ month: Int, _ day: Int, year: Int = 2027) -> SeasonalLarry.Moment {
        SeasonalLarry.current(on: at(year, month, day), timeZone: la)
    }

    func testPeriodsAcrossTheYear() {
        let expected: [(Int, Int, SeasonalLarry.Period)] = [
            (1, 1, .newYear), (1, 7, .newYear), (1, 8, .springBreakPrep),
            (2, 7, .springBreakPrep), (2, 8, .valentines), (2, 14, .valentines),
            (2, 15, .springBreakPrep), (2, 28, .springBreakPrep),
            (3, 1, .springBreak), (3, 31, .springBreak),
            (4, 1, .summerBody), (5, 20, .summerBody),
            (5, 21, .memorialDay), (5, 31, .memorialDay),
            (6, 1, .summerBody), (6, 30, .summerBody),
            (7, 1, .fourthOfJuly), (7, 4, .fourthOfJuly), (7, 5, .summer),
            (8, 31, .summer), (9, 1, .cuffing), (9, 15, .cuffing),
            (10, 20, .cuffing), (10, 21, .halloween), (10, 31, .halloween),
            (11, 1, .thanksgiving), (11, 25, .thanksgiving),
            (11, 26, .leftovers), (11, 30, .leftovers),
            (12, 1, .holidays), (12, 20, .holidays), (12, 25, .holidays),
            (12, 26, .newYearCountdown), (12, 31, .newYearCountdown),
        ]
        for (m, d, period) in expected {
            XCTAssertEqual(moment(m, d).period, period, "2027-" + String(m) + "-" + String(d))
        }
        XCTAssertEqual(moment(2, 10, year: 2028).period, .valentines)
        XCTAssertEqual(moment(1, 20).period, .springBreakPrep)
        XCTAssertEqual(moment(2, 3).period, .springBreakPrep)
    }

    func testFloatingHolidaysAndCountdowns() {
        let cal = SeasonalLarry.calendar(timeZone: la)
        func md(_ d: Date) -> [Int] { [cal.component(.month, from: d), cal.component(.day, from: d)] }
        XCTAssertEqual(md(SeasonalLarry.memorialDay(year: 2027, calendar: cal)), [5, 31])
        XCTAssertEqual(md(SeasonalLarry.memorialDay(year: 2026, calendar: cal)), [5, 25])
        XCTAssertEqual(md(SeasonalLarry.thanksgiving(year: 2027, calendar: cal)), [11, 25])
        XCTAssertEqual(md(SeasonalLarry.thanksgiving(year: 2026, calendar: cal)), [11, 26])

        XCTAssertEqual(moment(2, 20).name, "spring break")
        XCTAssertEqual(moment(2, 20).daysUntil, 9)
        XCTAssertEqual(moment(2, 20, year: 2028).daysUntil, 10)
        XCTAssertEqual(moment(1, 18).daysUntil, 42)
        XCTAssertTrue(SeasonalLarry.lines(for: moment(1, 18)).contains("Six weeks till spring break and you're eating like it's Thanksgiving."))
        XCTAssertFalse(SeasonalLarry.lines(for: moment(2, 20)).contains("Six weeks till spring break and you're eating like it's Thanksgiving."))
        XCTAssertEqual(moment(6, 1).daysUntil, 30)
        XCTAssertEqual(moment(7, 4).daysUntil, 0)
        XCTAssertEqual(moment(12, 31).name, "New Year")
        XCTAssertEqual(moment(12, 31).daysUntil, 1)

        let april = SeasonalLarry.lines(for: moment(4, 5))
        XCTAssertTrue(april.contains("Summer bodies are built in April, not the night before the pool party."))
        XCTAssertTrue(april.contains(where: { $0.contains("weeks till summer") }))
        XCTAssertFalse(SeasonalLarry.lines(for: moment(6, 5)).contains("Summer bodies are built in April, not the night before the pool party."))
        XCTAssertFalse(SeasonalLarry.lines(for: moment(5, 31)).contains("Memorial Day is coming. So is your shirt coming off. Think about that."))
        // March 14, 2027 is the daylight saving change in the US.
        XCTAssertEqual(moment(10, 20).name, "cuffing season")
        XCTAssertEqual(moment(10, 21).daysUntil, 10)
    }

    func testUsesLocalTimeZone() {
        // 2027-03-01 02:00 UTC is still February 28 in Los Angeles and March 1 in Tokyo.
        let utc = TimeZone(secondsFromGMT: 0)!
        let instant = at(2027, 3, 1, hour: 2, zone: utc)
        let west = SeasonalLarry.current(on: instant, timeZone: la)
        let east = SeasonalLarry.current(on: instant, timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        XCTAssertEqual(west.period, .springBreakPrep)
        XCTAssertEqual(west.daysUntil, 1)
        XCTAssertEqual(west.localDate, "2027-02-28")
        XCTAssertEqual(east.period, .springBreak)
        XCTAssertEqual(east.localDate, "2027-03-01")
        let context = west.context
        XCTAssertEqual(context["name"] as? String, "spring break")
        XCTAssertEqual(context["days_until"] as? Int, 1)
        XCTAssertTrue(JSONSerialization.isValidJSONObject(context))
    }

    func testEveryDayHasEnoughCleanLines() {
        let cal = SeasonalLarry.calendar(timeZone: la)
        var seen = Set<SeasonalLarry.Period>()
        for year in [2027, 2028] {
            var day = at(year, 1, 1)
            while cal.component(.year, from: day) == year {
                let m = SeasonalLarry.current(on: day, timeZone: la)
                seen.insert(m.period)
                let lines = SeasonalLarry.lines(for: m)
                XCTAssertGreaterThanOrEqual(Set(lines).count, 4, m.localDate)
                XCTAssertGreaterThanOrEqual(m.daysUntil, 0, m.localDate)
                for line in lines {
                    XCTAssertFalse(line.contains("—"), line)
                    XCTAssertFalse(line.contains("–"), line)
                    XCTAssertFalse(line.contains("·"), line)
                    XCTAssertEqual(LarrySpeechStyle.clean(line), line, m.localDate)
                }
                day = cal.date(byAdding: .day, value: 1, to: day)!
            }
        }
        XCTAssertEqual(seen, Set(SeasonalLarry.Period.allCases))
    }

    func testSeasonalLinesAppearOnlySometimes() {
        let date = at(2027, 9, 15)
        let pool = SeasonalLarry.lines(for: moment(9, 15))
        var seasonal = 0
        for roll in 0..<SeasonalLarry.rollRange {
            var first = true
            let result = SeasonalLarry.mix("Original line.", on: date, timeZone: la, randomIndex: { _ in
                if first { first = false; return roll }
                return 0
            })
            if result == "Original line." { continue }
            seasonal += 1
            XCTAssertTrue(pool.contains(result))
        }
        XCTAssertEqual(seasonal, 2)
        let rate = Double(seasonal) / Double(SeasonalLarry.rollRange)
        XCTAssertGreaterThanOrEqual(rate, 0.2)
        XCTAssertLessThanOrEqual(rate, 0.25)

        let a = SeasonalLarry.pick(on: date, timeZone: la, randomIndex: { _ in 0 })
        let b = SeasonalLarry.pick(on: date, timeZone: la, randomIndex: { _ in 0 })
        XCTAssertNotEqual(a, b)
    }

    func testLocalLoggingKeepsNutritionFacts() {
        let seasonal = SeasonalLarry.lines(for: SeasonalLarry.current())
        let roast = LarryDrillSergeant.suffix(for: "Pizza", calories: 700, seasonalRandomIndex: { _ in 0 })
        XCTAssertTrue(seasonal.contains(roast.trimmingCharacters(in: .whitespaces)))
        let normal = LarryDrillSergeant.suffix(for: "Pizza", calories: 700, seasonalRandomIndex: { n in n == SeasonalLarry.rollRange ? 8 : 0 })
        XCTAssertTrue(LarryDrillSergeant.roasts.contains(normal.trimmingCharacters(in: .whitespaces)))
        let plain = LarryDrillSergeant.suffix(for: "Apple", calories: 90, seasonalRandomIndex: { _ in 0 })
        XCTAssertTrue(plain == " Macros don't lie!" || LarryDrillSergeant.roasts.contains(plain.trimmingCharacters(in: .whitespaces)))
    }
}
