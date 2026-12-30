import XCTest
@testable import FunFitnessTrainer

final class TodayHeroCardTests: XCTestCase {
    func testProgressTracksPartialConsumption() {
        let p = TodayHeroProgress(eaten: 120, target: 2306)
        XCTAssertEqual(p.fraction, 120.0 / 2306.0, accuracy: 0.0001)
        XCTAssertFalse(p.isOver)
        XCTAssertEqual(p.overflowFraction, 0)
    }

    func testEmptyAndInvalidTargetsStayEmpty() {
        for p in [
            TodayHeroProgress(eaten: 0, target: 2306),
            TodayHeroProgress(eaten: -10, target: 2306),
            TodayHeroProgress(eaten: 10, target: 0),
            TodayHeroProgress(eaten: 10, target: -5),
            TodayHeroProgress(eaten: .nan, target: 100),
            TodayHeroProgress(eaten: 10, target: .infinity)
        ] {
            XCTAssertEqual(p.fraction, 0)
        }
    }

    func testExactTargetAndOverflow() {
        let exact = TodayHeroProgress(eaten: 2000, target: 2000)
        XCTAssertEqual(exact.fraction, 1)
        XCTAssertFalse(exact.isOver)

        let over = TodayHeroProgress(eaten: 2500, target: 2000)
        XCTAssertEqual(over.fraction, 1)
        XCTAssertTrue(over.isOver)
        XCTAssertEqual(over.overflowFraction, 0.25, accuracy: 0.0001)

        XCTAssertEqual(TodayHeroProgress(eaten: 5000, target: 2000).overflowFraction, 1)
    }

    func testMissingWeightGoalKeepsCurrentWeightFallback() {
        let settings = UserSettings(weightKg: GoalWeightMath.kilograms(fromLb: 180), goalWeightKg: nil)
        let empty = settings.goalSnapshot
        XCTAssertEqual(empty.displayCurrent, 180)
        XCTAssertEqual(empty.displayGoal, 180)
        XCTAssertEqual(empty.displayToGo, 0)

        settings.goalWeightKg = GoalWeightMath.kilograms(fromLb: 170)
        XCTAssertEqual(settings.goalSnapshot.displayGoal, 170)
        XCTAssertEqual(settings.goalSnapshot.displayToGo, 10)
    }

    func testNoSettingsHasNoMacroTarget() {
        XCTAssertNil(DaySummaryService.foodTarget(from: nil))
    }
}
