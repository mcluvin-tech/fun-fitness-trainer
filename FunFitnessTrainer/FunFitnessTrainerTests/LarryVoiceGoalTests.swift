import XCTest
@testable import FunFitnessTrainer

final class LarryClipSelectorTests: XCTestCase {
    private let lines = [
        LarryLine(id: "greet_01", trigger: "greeting", text: "One", file: "greet_01.mp3", durationS: 1, shouting: true),
        LarryLine(id: "greet_02", trigger: "greeting", text: "Two", file: "greet_02.mp3", durationS: 1, shouting: true),
        LarryLine(id: "menu_lunch", trigger: "menu_intro", text: "Check out my menu for lunch.", file: "menu_lunch.mp3", durationS: 1, shouting: false),
        LarryLine(id: "goal_01", trigger: "goal_weight", text: "You gonna make it to your goal", file: "goal_01.mp3", durationS: 1, shouting: true),
    ]

    func testDoesNotRepeatTheSameClipBackToBack() {
        let first = LarryClipSelector.pick(trigger: "greeting", from: lines, avoiding: [])
        let second = LarryClipSelector.pick(trigger: "greeting", from: lines, avoiding: [first?.id ?? ""])
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first?.id, second?.id)
    }

    func testUnknownLineIDFallsBackToTheTrigger() {
        let picked = LarryClipSelector.resolve(lineID: "not_a_real_clip", trigger: "goal_weight", lines: lines, avoiding: [])
        XCTAssertEqual(picked?.id, "goal_01")
    }

    func testKnownLineIDIsUsed() {
        let picked = LarryClipSelector.resolve(lineID: "menu_lunch", trigger: "greeting", lines: lines, avoiding: [])
        XCTAssertEqual(picked?.id, "menu_lunch")
    }

    func testLunchAskMapsToTheLunchClip() {
        XCTAssertEqual(LarryClipSelector.menuTriggerID(for: "what should I eat for lunch?"), "menu_lunch")
        XCTAssertEqual(LarryClipSelector.menuTriggerID(for: "dinner ideas"), "menu_dinner")
    }

    func testOldChatJSONWithoutLineIDStillDecodes() throws {
        let json = #"{"reply":"Logged it."}"#.data(using: .utf8)!
        let response = try JSONDecoder().decode(TrainerChatResponse.self, from: json)
        XCTAssertEqual(response.reply, "Logged it.")
        XCTAssertNil(response.line_id)
        XCTAssertNil(response.card)
    }

    func testChatJSONReadsLineIDAndMenuCard() throws {
        let json = """
        {"reply":"Check out my menu for lunch.","line_id":"menu_lunch","card":{"type":"menu","title":"Lunch","items":[{"name":"Chicken rice bowl","cal":620,"protein":48}]}}
        """.data(using: .utf8)!
        let response = try JSONDecoder().decode(TrainerChatResponse.self, from: json)
        XCTAssertEqual(response.line_id, "menu_lunch")
        XCTAssertEqual(response.card?.items.first?.cal, 620)
        XCTAssertEqual(response.card?.items.first?.protein, 48)
    }
}

final class GoalPopupGateTests: XCTestCase {
    func testShowsOncePerDayAndSkipsWhenAnotherReactionIsUp() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = Date(timeIntervalSince1970: 1_700_000_000)
        let key = GoalPopupGate.dayKey(today, calendar: calendar)
        XCTAssertTrue(GoalPopupGate.shouldPresent(now: today, lastShownDay: nil, hasGoal: true, otherReactionVisible: false, calendar: calendar))
        XCTAssertFalse(GoalPopupGate.shouldPresent(now: today, lastShownDay: key, hasGoal: true, otherReactionVisible: false, calendar: calendar))
        XCTAssertFalse(GoalPopupGate.shouldPresent(now: today, lastShownDay: nil, hasGoal: true, otherReactionVisible: true, calendar: calendar))
        XCTAssertFalse(GoalPopupGate.shouldPresent(now: today, lastShownDay: nil, hasGoal: false, otherReactionVisible: false, calendar: calendar))
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        XCTAssertTrue(GoalPopupGate.shouldPresent(now: tomorrow, lastShownDay: key, hasGoal: true, otherReactionVisible: false, calendar: calendar))
    }

    func testProgressAndCountdownUseTheStartingWeight() {
        let start = GoalWeightMath.kilograms(fromLb: 210)
        let current = GoalWeightMath.kilograms(fromLb: 198)
        let goal = GoalWeightMath.kilograms(fromLb: 180)
        XCTAssertEqual(GoalWeightMath.toGo(currentKg: current, goalKg: goal, imperial: true), 18)
        XCTAssertEqual(GoalWeightMath.progress(startKg: start, currentKg: current, goalKg: goal), 0.4, accuracy: 0.02)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6))!
        let target = calendar.date(from: DateComponents(year: 2027, month: 3, day: 13))!
        XCTAssertEqual(GoalWeightMath.daysUntil(target, now: now, calendar: calendar), 97)
        XCTAssertEqual(GoalWeightMath.countdown(eventName: "Spring break", days: 97), "Spring break in 97 days")
    }

    func testRulerSnapsToHalfStepsInsideTheRange() {
        XCTAssertEqual(GoalWeightSetupMath.snap(180.2), 180, accuracy: 0.001)
        XCTAssertEqual(GoalWeightSetupMath.snap(180.3), 180.5, accuracy: 0.001)
        XCTAssertEqual(GoalWeightSetupMath.snap(49), 50, accuracy: 0.001)
        XCTAssertEqual(GoalWeightSetupMath.snap(900, upper: 450), 450, accuracy: 0.001)
    }

    func testGapLabelSaysLoseOrGain() {
        XCTAssertEqual(GoalWeightSetupMath.gapLabel(current: 198, goal: 180, unit: "lb"), "18 lb to lose")
        XCTAssertEqual(GoalWeightSetupMath.gapLabel(current: 180, goal: 190, unit: "lb"), "10 lb to gain")
        XCTAssertEqual(GoalWeightSetupMath.gapLabel(current: 180, goal: 180, unit: "lb"), "Holding steady")
    }

    func testPaceUsesTheDaysUntilTheDate() {
        let pace = GoalWeightSetupMath.pacePerWeek(current: 198, goal: 180, days: 96)
        XCTAssertEqual(pace, 18 / (96.0 / 7), accuracy: 0.01)
        XCTAssertFalse(GoalWeightSetupMath.isAggressive(pacePerWeek: pace, losing: true))
        XCTAssertTrue(GoalWeightSetupMath.isAggressive(pacePerWeek: 2.4, losing: true))
        XCTAssertEqual(GoalWeightSetupMath.pacePerWeek(current: 198, goal: 180, days: 0), 0, accuracy: 0.001)
    }
}

final class LarryHangRegressionTests: XCTestCase {
    func testVoiceHandoffIsAcceptedWhileThinking() {
        XCTAssertTrue(
            LarrySendGate.canAccept(
                text: "what else should I eat for breakfast today",
                isLoading: false,
                isThinking: true,
                continuingVoiceTurn: true
            )
        )
    }

    func testTypedSendStaysBlockedWhileThinking() {
        XCTAssertFalse(
            LarrySendGate.canAccept(
                text: "what else should I eat for breakfast today",
                isLoading: false,
                isThinking: true,
                continuingVoiceTurn: false
            )
        )
    }

    func testBreakfastSuggestionQuestionIsAnOpenMealAsk() {
        XCTAssertTrue(TrainerService.isOpenMealAsk("what else should I eat for breakfast today"))
        let pack = TrainerService.mealSuggestionPack(
            remaining: MacroTotals(calories: 1800, proteinG: 140, carbsG: 160, fatG: 50),
            goal: MacroGoalPayload(calories: 2200, proteinG: 160, carbsG: 200, fatG: 70),
            utterance: "what else should I eat for breakfast today"
        )
        XCTAssertFalse(pack.spoken.isEmpty)
        XCTAssertFalse(pack.plates.isEmpty)
    }

    func testThinkingFallbackCopyHasNoEmDashAndOffersRetry() {
        XCTAssertFalse(LarryThinkingFallback.line.contains("\u{2014}"))
        XCTAssertTrue(LarryThinkingFallback.line.localizedCaseInsensitiveContains("retry"))
        XCTAssertEqual(LarryThinkingFallback.timeoutSeconds, 24)
    }
}
