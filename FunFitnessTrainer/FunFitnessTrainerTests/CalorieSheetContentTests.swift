import XCTest
@testable import FunFitnessTrainer

final class CalorieSheetContentTests: XCTestCase {
    private func luke(
        goalLb: Double? = 170,
        weekly: Double? = -1.5,
        activity: ActivityLevel = .active,
        goalType: GoalType = .lose,
        diet: DietStyle = .balanced,
        nudge: Double? = nil,
        sex: Sex = .male,
        weightLb: Double = 180,
        age: Int = 30,
        heightCm: Double = 180
    ) -> UserSettings {
        UserSettings(
            sex: sex,
            age: age,
            heightCm: heightCm,
            weightKg: GoalWeightMath.kilograms(fromLb: weightLb),
            goalWeightKg: goalLb.map { GoalWeightMath.kilograms(fromLb: $0) },
            weeklyLbChangeTarget: weekly,
            usesImperialUnits: true,
            activity: activity,
            goalType: goalType,
            dietStyle: diet,
            calorieNudgeKcal: nudge
        )
    }

    private func assertCleanCopy(_ content: CalorieSheetContent, file: StaticString = #filePath, line: UInt = #line) {
        for text in content.allText {
            XCTAssertFalse(text.contains("~"), "tilde in: \(text)", file: file, line: line)
            XCTAssertFalse(text.contains("\u{2014}"), "em dash in: \(text)", file: file, line: line)
            XCTAssertFalse(text.contains("\u{2013}"), "en dash in: \(text)", file: file, line: line)
        }
    }

    func testLukeCutMatchesThePlanMath() {
        let settings = luke()
        let plan = GoalCalculator.buildPlan(for: settings)
        let c = CalorieSheetContent.make(for: settings)

        XCTAssertEqual(c.burn.title, "Your burn")
        XCTAssertEqual(c.burn.value, grouped(Int(plan.maintenanceCalories)))
        XCTAssertTrue(c.burn.detail.contains("180 lb"), c.burn.detail)
        XCTAssertTrue(c.burn.detail.contains("active"), c.burn.detail)

        XCTAssertEqual(c.adjustment.title, "Your cut")
        let cut = Int(plan.calculatedCalories) - Int(plan.maintenanceCalories)
        XCTAssertLessThan(cut, 0)
        XCTAssertEqual(c.adjustment.value, "\u{2212}\(grouped(-cut))")
        XCTAssertTrue(c.adjustment.detail.contains("1.5 lb a week"), c.adjustment.detail)

        XCTAssertEqual(c.number.title, "Your number")
        XCTAssertEqual(c.number.value, grouped(Int(plan.targetCalories)))
        XCTAssertEqual(Int(plan.maintenanceCalories) + cut, Int(plan.calculatedCalories))
        XCTAssertTrue(c.number.detail.hasPrefix("Eat this today."), c.number.detail)
        XCTAssertTrue(c.number.detail.contains("170 lb is about"), c.number.detail)
        XCTAssertTrue(c.number.detail.contains("weeks away"), c.number.detail)
        XCTAssertEqual(c.speech, "Listen up. Here's where \(grouped(Int(plan.targetCalories))) comes from.")
        XCTAssertTrue(c.burn.value.contains(","), c.burn.value)
        assertCleanCopy(c)
    }

    func testBalancedSplitUsesPlanMacrosAndSharesSumTo100() {
        let settings = luke()
        let plan = GoalCalculator.buildPlan(for: settings)
        let c = CalorieSheetContent.make(for: settings)
        XCTAssertEqual(c.splitTitle, "Your Balanced split")
        XCTAssertEqual(c.macros.map(\.grams), [Int(plan.macros.proteinG), Int(plan.macros.carbsG), Int(plan.macros.fatG)])
        XCTAssertEqual(c.macros.map(\.percent).reduce(0, +), 100)
        XCTAssertTrue(c.splitNote.hasPrefix("Balanced only changes this split, not your calorie total."))
    }

    func testOtherDietsGetTheirOwnSplitCopy() {
        for diet in [DietStyle.keto, .paleo, .carnivore] {
            let settings = luke(diet: diet)
            let plan = GoalCalculator.buildPlan(for: settings)
            let c = CalorieSheetContent.make(for: settings)
            XCTAssertEqual(c.splitTitle, "Your \(diet.displayName) split")
            XCTAssertTrue(c.splitNote.hasPrefix("\(diet.displayName) only changes this split, not your calorie total."), c.splitNote)
            XCTAssertEqual(c.macros.map(\.grams), [Int(plan.macros.proteinG), Int(plan.macros.carbsG), Int(plan.macros.fatG)])
            XCTAssertEqual(c.macros.map(\.percent).reduce(0, +), 100)
            XCTAssertEqual(c.number.value, grouped(Int(plan.targetCalories)))
            assertCleanCopy(c)
        }
        let carnivore = CalorieSheetContent.make(for: luke(diet: .carnivore))
        XCTAssertEqual(carnivore.macros[1].grams, 0)
        XCTAssertEqual(carnivore.macros[1].percent, 0)
    }

    func testNoGoalWeightLeavesOutTheCountdown() {
        let settings = luke(goalLb: nil, weekly: -1.0)
        let c = CalorieSheetContent.make(for: settings)
        XCTAssertFalse(c.number.detail.contains("weeks away"), c.number.detail)
        XCTAssertFalse(c.number.detail.contains("week away"), c.number.detail)
        XCTAssertTrue(c.number.detail.contains("Set a goal weight"), c.number.detail)
        XCTAssertEqual(c.adjustment.title, "Your cut")
        assertCleanCopy(c)
    }

    func testMaintenanceGoalHoldsSteady() {
        let settings = luke(goalLb: 180, weekly: 0, goalType: .maintain)
        let plan = GoalCalculator.buildPlan(for: settings)
        let c = CalorieSheetContent.make(for: settings)
        XCTAssertEqual(plan.goalType, .maintain)
        XCTAssertEqual(c.adjustment.title, "Your hold")
        XCTAssertEqual(c.adjustment.value, "0")
        XCTAssertEqual(c.number.value, c.burn.value)
        XCTAssertFalse(c.number.detail.contains("weeks away"), c.number.detail)
        assertCleanCopy(c)
    }

    func testGainGoalShowsASurplus() {
        let settings = luke(goalLb: 190, weekly: 0.5, goalType: .gain)
        let plan = GoalCalculator.buildPlan(for: settings)
        let c = CalorieSheetContent.make(for: settings)
        XCTAssertEqual(plan.goalType, .gain)
        XCTAssertEqual(c.adjustment.title, "Your surplus")
        let added = Int(plan.calculatedCalories) - Int(plan.maintenanceCalories)
        XCTAssertGreaterThan(added, 0)
        XCTAssertEqual(c.adjustment.value, "+\(grouped(added))")
        XCTAssertTrue(c.adjustment.detail.contains("gain 0.5 lb a week"), c.adjustment.detail)
        XCTAssertTrue(c.number.detail.contains("190 lb is about"), c.number.detail)
        assertCleanCopy(c)
    }

    private func floorSettings(nudge: Double? = nil) -> UserSettings {
        luke(goalLb: 100, weekly: -2.0, activity: .sedentary, nudge: nudge, sex: .female, weightLb: 120, age: 60, heightCm: 150)
    }

    func testFloorIsCalledOutInStepThree() {
        let settings = floorSettings()
        let plan = GoalCalculator.buildPlan(for: settings)
        let floor = Int(GoalCalculator.dailyCalorieFloor(for: settings))
        XCTAssertEqual(floor, 1400)
        XCTAssertEqual(Int(plan.calculatedCalories), floor, "test setup should hit the floor")
        let c = CalorieSheetContent.make(for: settings)
        XCTAssertTrue(c.number.detail.contains("1,400 cal floor keeps it from going lower"), c.number.detail)
        // Step 2 shows the trim that actually happened, so the steps still add up.
        let cut = floor - Int(plan.maintenanceCalories)
        XCTAssertEqual(c.adjustment.value, cut < 0 ? "\u{2212}\(grouped(-cut))" : (cut > 0 ? "+\(cut)" : "0"))
        XCTAssertTrue(c.budgetOptions.dropFirst().allSatisfy { !$0.isEnabled })
        XCTAssertTrue(c.budgetSubtitle.contains("already on the 1,400 cal floor"), c.budgetSubtitle)
        assertCleanCopy(c)
    }

    func testBudgetOptionsFollowThePlanAndDisableOnesPastTheFloor() {
        let settings = luke()
        let plan = GoalCalculator.buildPlan(for: settings)
        let c = CalorieSheetContent.make(for: settings)
        let calculated = Int(plan.calculatedCalories)
        XCTAssertEqual(c.budgetOptions.map(\.nudge), [0, 100, 200, 300])
        XCTAssertEqual(c.budgetOptions.map(\.calories), [calculated, calculated - 100, calculated - 200, calculated - 300])
        XCTAssertEqual(c.budgetOptions.map(\.label), ["Plan", "\u{2212}100", "\u{2212}200", "\u{2212}300"])
        XCTAssertTrue(c.budgetOptions[0].isSelected)
        XCTAssertTrue(c.budgetOptions.allSatisfy(\.isEnabled))
        XCTAssertTrue(c.budgetSubtitle.contains("below 1,600 cal"), c.budgetSubtitle)

        // Close to the floor: only options that stay at or above it remain enabled.
        let near = luke(goalLb: 120, weekly: -2.0, activity: .sedentary, sex: .female, weightLb: 130, age: 55, heightCm: 155)
        let nearPlan = GoalCalculator.buildPlan(for: near)
        let nearContent = CalorieSheetContent.make(for: near)
        for option in nearContent.budgetOptions where option.nudge > 0 {
            XCTAssertEqual(option.isEnabled, Double(option.nudge) <= nearPlan.maxCalorieNudge, "option \(option.nudge)")
            if option.isEnabled {
                XCTAssertGreaterThanOrEqual(Double(option.calories), GoalCalculator.dailyCalorieFloor(for: near))
            }
        }
    }

    func testChosenBudgetChangesTheNumberAndStaysSelected() {
        let settings = luke(nudge: 200)
        let plan = GoalCalculator.buildPlan(for: settings)
        XCTAssertEqual(Int(plan.calorieNudge), 200)
        let c = CalorieSheetContent.make(for: settings)
        XCTAssertEqual(c.number.value, grouped(Int(plan.calculatedCalories) - 200))
        XCTAssertTrue(c.number.detail.contains("minus the 200 you pulled off"), c.number.detail)
        XCTAssertEqual(c.budgetOptions.first(where: \.isSelected)?.nudge, 200)
        XCTAssertEqual(c.speech, "Listen up. Here's where \(grouped(Int(plan.targetCalories))) comes from.")
        XCTAssertNil(c.customNudgeNote)
    }

    func testOlderSliderStepIsStillHonored() {
        let settings = luke(nudge: 50)
        let plan = GoalCalculator.buildPlan(for: settings)
        let c = CalorieSheetContent.make(for: settings)
        XCTAssertEqual(Int(plan.calorieNudge), 50)
        XCTAssertFalse(c.budgetOptions.contains(where: \.isSelected))
        XCTAssertEqual(c.customNudgeNote, "You're 50 cal under plan, at \(grouped(Int(plan.targetCalories))).")
        XCTAssertEqual(c.number.value, grouped(Int(plan.targetCalories)))
    }

    func testMetricUnitsUseKilograms() {
        let settings = luke()
        settings.usesImperialUnits = false
        let c = CalorieSheetContent.make(for: settings)
        XCTAssertTrue(c.burn.detail.contains("kg"), c.burn.detail)
        XCTAssertTrue(c.number.detail.contains("kg"), c.number.detail)
        XCTAssertFalse(c.burn.detail.contains("lb"), c.burn.detail)
    }

    func testSharePercentsRoundToOneHundred() {
        XCTAssertEqual(CalorieSheetContent.sharePercents([720, 940, 648]).reduce(0, +), 100)
        XCTAssertEqual(CalorieSheetContent.sharePercents([1, 1, 1]).reduce(0, +), 100)
        XCTAssertEqual(CalorieSheetContent.sharePercents([0, 0, 0]), [0, 0, 0])
        XCTAssertEqual(CalorieSheetContent.paceText(1.5), "1.5")
        XCTAssertEqual(CalorieSheetContent.paceText(1.0), "1")
        XCTAssertNil(CalorieSheetContent.paceText(0))
    }
}
