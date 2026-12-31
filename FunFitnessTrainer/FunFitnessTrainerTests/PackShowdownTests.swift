import XCTest
@testable import FunFitnessTrainer

final class PackShowdownTests: XCTestCase {
    private func entry(_ name: String, pct: Int?, grams: Double = 100, streak: Int = 1, you: Bool = false) -> PackLeaderboardEntry {
        PackLeaderboardEntry(id: name, name: name, isYou: you, proteinG: grams, proteinPct: pct, streakDays: streak)
    }

    func testSamplePackRanksChrisFirstAndJakeLast() {
        let standings = PackShowdownMath.standings(PackSampleData.leaderboard)
        XCTAssertEqual(standings.map(\.entry.name), ["Chris", "Maria", "Jake"])
        XCTAssertEqual(standings.map(\.rank), [1, 2, 3])
        XCTAssertEqual(
            PackShowdownMath.callout(for: standings),
            "Jake, you're in last place. Burgers aren't a training plan. Move it!"
        )
    }

    func testTiesShareRankAndNextRankSkips() {
        let standings = PackShowdownMath.standings([
            entry("Ann", pct: 90),
            entry("Bob", pct: 90),
            entry("Cal", pct: 40),
        ])
        XCTAssertEqual(standings.map(\.rank), [1, 1, 3])
        XCTAssertEqual(PackShowdownMath.podium(standings).count, 3)
    }

    func testTwoMembersPodiumIsJustThoseTwo() {
        let standings = PackShowdownMath.standings([
            entry("Maria", pct: 70),
            entry("Jake", pct: 20),
        ])
        XCTAssertEqual(PackShowdownMath.podium(standings).map(\.entry.name), ["Maria", "Jake"])
        XCTAssertEqual(
            PackShowdownMath.callout(for: standings),
            "Jake, you're in last place. Burgers aren't a training plan. Move it!"
        )
    }

    func testSoloPackInvitesInsteadOfRoasting() {
        let standings = PackShowdownMath.standings([entry("You", pct: 50, you: true)])
        XCTAssertEqual(standings.count, 1)
        XCTAssertEqual(
            PackShowdownMath.callout(for: standings),
            "It's just you in the pack so far. Invite a friend and start the showdown."
        )
        XCTAssertNil(PackShowdownMath.callout(for: []))
    }

    func testYouInLastPlaceUsesSecondPerson() {
        let standings = PackShowdownMath.standings([
            entry("Chris", pct: 80),
            entry("You", pct: 10, you: true),
        ])
        XCTAssertEqual(
            PackShowdownMath.callout(for: standings),
            "You're in last place. Burgers aren't a training plan. Move it!"
        )
    }

    func testTiedLastPlaceAndFullTie() {
        let tiedLast = PackShowdownMath.standings([
            entry("Chris", pct: 80),
            entry("Jake", pct: 20),
            entry("Maria", pct: 20),
        ])
        XCTAssertEqual(
            PackShowdownMath.callout(for: tiedLast),
            "Jake and Maria are tied for last place. Protein doesn't log itself. Move it!"
        )
        let fullTie = PackShowdownMath.standings([
            entry("Chris", pct: 50),
            entry("Jake", pct: 50),
        ])
        XCTAssertEqual(
            PackShowdownMath.callout(for: fullTie),
            "Dead tie across the pack. Somebody log some protein and break it."
        )
    }

    func testMembersWithoutGoalSortLastByGrams() {
        let standings = PackShowdownMath.standings([
            entry("NoGoalLow", pct: nil, grams: 10),
            entry("Scored", pct: 5, grams: 5),
            entry("NoGoalHigh", pct: nil, grams: 400),
        ])
        XCTAssertEqual(standings.map(\.entry.name), ["Scored", "NoGoalHigh", "NoGoalLow"])
    }

    func testFormattingAndInviteCopy() {
        XCTAssertEqual(PackShowdownMath.percentText(86), "86%")
        XCTAssertEqual(PackShowdownMath.percentText(1250), "1,250%")
        XCTAssertEqual(PackShowdownMath.percentText(nil), "No goal")
        XCTAssertEqual(PackShowdownMath.streakText(0), "0 day streak")
        XCTAssertEqual(PackShowdownMath.streakText(6), "6 day streak")
        let invite = PackShowdownMath.inviteMessage(code: "GAINS7")
        XCTAssertTrue(invite.contains("GAINS7"))
        XCTAssertTrue(invite.contains("funfitnesstrainer://pack?code=GAINS7"))
        let copy = [
            invite,
            PackShowdownMath.callout(for: PackShowdownMath.standings(PackSampleData.leaderboard)) ?? "",
        ]
        for text in copy {
            XCTAssertFalse(text.contains("\u{2014}"), "Pack copy should not use em dashes: \(text)")
        }
    }

    func testDaysElapsedThisWeekIsBetweenOneAndSeven() {
        let days = PackShowdownMath.daysElapsedThisWeek()
        XCTAssertGreaterThanOrEqual(days, 1)
        XCTAssertLessThanOrEqual(days, 7)
    }
}
