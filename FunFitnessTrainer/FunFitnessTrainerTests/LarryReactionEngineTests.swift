import XCTest
@testable import FunFitnessTrainer

final class LarryReactionEngineTests: XCTestCase {
    private let goal = MacroGoalPayload(calories: 2117, proteinG: 175, carbsG: 230, fatG: 70)

    // MARK: - Nutrition is about the room left, not the food name

    func testIceCreamEarlyInTheDayIsNeutral() {
        let category = judge(
            delta: MacroTotals(calories: 420, proteinG: 7, carbsG: 48, fatG: 22),
            previous: MacroTotals(calories: 280, proteinG: 18, carbsG: 30, fatG: 10)
        )
        XCTAssertEqual(category, .neutral)
    }

    func testIceCreamThatBlowsTheLastHundredCaloriesIsADisaster() {
        let category = judge(
            delta: MacroTotals(calories: 500, proteinG: 8, carbsG: 55, fatG: 26),
            previous: MacroTotals(calories: 2017, proteinG: 110, carbsG: 200, fatG: 60)
        )
        XCTAssertEqual(category, .disaster)
    }

    func testSameDessertMacrosStayNeutralWhenTheDayStillHasRoom() {
        let early = judge(
            delta: MacroTotals(calories: 200, proteinG: 10, carbsG: 24, fatG: 9),
            previous: MacroTotals(calories: 1176, proteinG: 116, carbsG: 120, fatG: 40)
        )
        XCTAssertEqual(early, .neutral)
    }

    func testBurgerThatCoversNeededProteinInsideCaloriesIsGreat() {
        let category = judge(
            delta: MacroTotals(calories: 650, proteinG: 42, carbsG: 40, fatG: 28),
            previous: MacroTotals(calories: 1200, proteinG: 80, carbsG: 110, fatG: 40)
        )
        XCTAssertEqual(category, .great)
    }

    func testHelpfulProteinMealThatIsNotABlowoutIsGood() {
        let category = judge(
            delta: MacroTotals(calories: 220, proteinG: 28, carbsG: 8, fatG: 6),
            previous: MacroTotals(calories: 900, proteinG: 50, carbsG: 80, fatG: 30)
        )
        XCTAssertEqual(category, .good)
    }

    func testHighCaloriesWithWeakProteinAgainstATightRemainderIsQuestionable() {
        let category = judge(
            delta: MacroTotals(calories: 550, proteinG: 8, carbsG: 70, fatG: 22),
            previous: MacroTotals(calories: 1500, proteinG: 70, carbsG: 140, fatG: 40)
        )
        XCTAssertEqual(category, .questionable)
    }

    func testMeaningfulOvershootIsBad() {
        let category = judge(
            delta: MacroTotals(calories: 400, proteinG: 6, carbsG: 45, fatG: 18),
            previous: MacroTotals(calories: 1900, proteinG: 90, carbsG: 180, fatG: 55)
        )
        XCTAssertEqual(category, .bad)
    }

    func testTinyAddOnWhenAlreadyOverDoesNotBecomeADisaster() {
        let category = judge(
            delta: MacroTotals(calories: 30, proteinG: 0, carbsG: 7, fatG: 0),
            previous: MacroTotals(calories: 2500, proteinG: 140, carbsG: 250, fatG: 80)
        )
        XCTAssertEqual(category, .neutral)
    }

    func testMissingGoalUsesPortionAndProteinNotAFoodLabel() {
        let lean = LarryNutritionJudge.category(
            delta: MacroTotals(calories: 420, proteinG: 48, carbsG: 4, fatG: 8),
            previous: .init(),
            goal: nil
        )
        let heavy = LarryNutritionJudge.category(
            delta: MacroTotals(calories: 1500, proteinG: 12, carbsG: 160, fatG: 70),
            previous: .init(),
            goal: nil
        )
        XCTAssertEqual(lean, .great)
        XCTAssertEqual(heavy, .disaster)
    }

    // MARK: - Emotion, pose, motion

    func testCategoriesMapToDistinctEmotions() {
        XCTAssertEqual(LarryEmotion.forCategory(.great), .excited)
        XCTAssertEqual(LarryEmotion.forCategory(.good), .confident)
        XCTAssertEqual(LarryEmotion.forCategory(.neutral), .neutral)
        XCTAssertEqual(LarryEmotion.forCategory(.questionable), .skeptical)
        XCTAssertEqual(LarryEmotion.forCategory(.bad), .disappointed)
        XCTAssertEqual(LarryEmotion.forCategory(.disaster), .shocked)
    }

    func testReplyToneDrivesEmotionInsteadOfDefaultingHappy() {
        XCTAssertEqual(
            LarryEmotion.fromReply("HELL YEAH. That's what I'm talking about."),
            .excited
        )
        XCTAssertEqual(
            LarryEmotion.fromReply("Brother... what are we doing?"),
            .disappointed
        )
        XCTAssertEqual(LarryEmotion.fromReply("GOOD LORD."), .shocked)
        XCTAssertEqual(
            LarryEmotion.fromReply("Interesting strategy, champ."),
            .skeptical
        )
        XCTAssertEqual(
            LarryEmotion.fromReply("Sure, I can help with that."),
            .neutral
        )
    }

    func testNeutralDessertDoesNotUseHorrifiedDonutArt() {
        let horrified: Set<LarryVoicePose> = [.donutShock, .donutGlare, .donutCrush, .donut, .disbelief, .yell]
        for seed in 0..<6 {
            let pose = LarryPoseSelector.pose(for: .neutral, seed: seed, flavorText: "Ice Cream")
            XCTAssertFalse(horrified.contains(pose))
        }
    }

    func testDisasterDessertCanUseExistingShockArt() {
        let allowed: Set<LarryVoicePose> = [.donutShock, .donutCrush, .disbelief]
        for seed in 0..<6 {
            let pose = LarryPoseSelector.pose(for: .shocked, seed: seed, flavorText: "Ice Cream")
            XCTAssertTrue(allowed.contains(pose))
        }
    }

    func testExcitedPoseStaysInThePositiveCatalog() {
        let allowed: Set<LarryVoicePose> = [.cheering, .thumbsUp, .flex]
        for seed in 0..<6 {
            let pose = LarryPoseSelector.pose(for: .excited, seed: seed, flavorText: "Chicken breast")
            XCTAssertTrue(allowed.contains(pose))
        }
    }

    func testMotionsMatchEmotionsAndStayShort() {
        XCTAssertEqual(LarryReactionMotion.forEmotion(.excited), .popBounce)
        XCTAssertEqual(LarryReactionMotion.forEmotion(.confident), .scaleNod)
        XCTAssertEqual(LarryReactionMotion.forEmotion(.neutral), .fade)
        XCTAssertEqual(LarryReactionMotion.forEmotion(.skeptical), .tilt)
        XCTAssertEqual(LarryReactionMotion.forEmotion(.disappointed), .headShake)
        XCTAssertEqual(LarryReactionMotion.forEmotion(.shocked), .recoil)

        for motion in [LarryReactionMotion.popBounce, .scaleNod, .fade, .tilt, .headShake, .recoil] {
            let end = motion.keyframes.last?.time ?? 0
            XCTAssertGreaterThanOrEqual(end, 0.5)
            XCTAssertLessThanOrEqual(end, 1.2)
        }
    }

    // MARK: - Quotes

    func testQuotesRotateThroughACategoryBeforeRepeating() {
        var picker = LarryQuotePicker(randomIndex: { _ in 0 })
        let pool = LarryQuoteBank.lines(for: .neutral)
        var seen: [String] = []
        for _ in pool {
            seen.append(picker.pick(for: .neutral))
        }
        XCTAssertEqual(Set(seen).count, pool.count)
        let next = picker.pick(for: .neutral)
        XCTAssertNotEqual(next, seen.last)
        XCTAssertTrue(pool.contains(next))
    }

    func testTwinkieIsPissedEvenWhenTheDayStillHasRoom() {
        let presentation = present(
            mealName: "Twinkie",
            delta: MacroTotals(calories: 140, proteinG: 1, carbsG: 23, fatG: 4.5),
            previous: MacroTotals(calories: 400, proteinG: 30, carbsG: 40, fatG: 15)
        )
        XCTAssertEqual(presentation.category, .bad)
        XCTAssertEqual(presentation.emotion, .disappointed)
        XCTAssertEqual(presentation.quote, "That's going straight to your thighs.")
        XCTAssertTrue(presentation.pose.isNegative)
    }

    func testGenericTwinkieMacrosDoNotMakeLarryHappy() {
        let presentation = present(
            mealName: "Twinkie",
            delta: MacroTotals(calories: 200, proteinG: 10, carbsG: 15, fatG: 8),
            previous: MacroTotals(calories: 400, proteinG: 30, carbsG: 40, fatG: 15)
        )
        XCTAssertEqual(presentation.category, .bad)
        XCTAssertNotEqual(presentation.emotion, .excited)
        XCTAssertNotEqual(presentation.emotion, .confident)
        XCTAssertTrue(presentation.quote.lowercased().contains("thigh"))
    }

    func testChickenWithRoomStillGetsPraise() {
        let presentation = present(
            mealName: "Chicken breast",
            delta: MacroTotals(calories: 280, proteinG: 53, carbsG: 0, fatG: 6),
            previous: MacroTotals(calories: 400, proteinG: 30, carbsG: 40, fatG: 15)
        )
        XCTAssertEqual(presentation.category, .great)
        XCTAssertEqual(presentation.emotion, .skeptical)
        XCTAssertTrue(LarryQuoteBank.grudgingProtein.contains(presentation.quote), presentation.quote)
    }

    func testProteinDenseSnackGetsGrudgingApproval() {
        let presentation = present(
            mealName: "Egg whites",
            delta: MacroTotals(calories: 100, proteinG: 11, carbsG: 1, fatG: 0),
            previous: MacroTotals(calories: 400, proteinG: 30, carbsG: 40, fatG: 15)
        )
        XCTAssertEqual(presentation.emotion, .skeptical)
        XCTAssertTrue(LarryQuoteBank.grudgingProtein.contains(presentation.quote), presentation.quote)

        let donut = present(
            mealName: "Donut",
            delta: MacroTotals(calories: 250, proteinG: 4, carbsG: 31, fatG: 14),
            previous: MacroTotals(calories: 400, proteinG: 30, carbsG: 40, fatG: 15)
        )
        XCTAssertFalse(LarryQuoteBank.grudgingProtein.contains(donut.quote), donut.quote)
    }

    func testThighLineReadsAsPissed() {
        XCTAssertEqual(
            LarryEmotion.fromReply("That's going straight to your thighs."),
            .disappointed
        )
    }

    func testEveryCategoryHasSeveralLines() {
        for category in LarryReactionCategory.allCases {
            XCTAssertGreaterThanOrEqual(LarryQuoteBank.lines(for: category).count, 6)
        }
    }

    private func judge(delta: MacroTotals, previous: MacroTotals) -> LarryReactionCategory {
        LarryNutritionJudge.category(delta: delta, previous: previous, goal: goal)
    }

    private func present(mealName: String, delta: MacroTotals, previous: MacroTotals) -> LarryReactionPresentation {
        LarryReactionComposer.present(snapshot: LarryReactionSnapshot(
            mealName: mealName,
            delta: delta,
            previousConsumed: previous,
            newConsumed: previous + delta,
            goal: goal,
            mealsLoggedToday: 2,
            loggedMealCount: 1,
            streakDays: 1
        ))
    }
}

final class VoiceTurnMachineTests: XCTestCase {
    func testLogThenLogAgain() {
        var machine = VoiceTurnMachine()
        let first = machine.beginListening()
        XCTAssertEqual(machine.phase, .listening)
        machine.beginProcessing()
        XCTAssertEqual(machine.phase, .processing)
        XCTAssertTrue(machine.beginSpeaking(for: first))
        XCTAssertEqual(machine.phase, .speaking)

        machine.finishToIdle()
        XCTAssertEqual(machine.phase, .idle)
        let second = machine.beginListening()
        XCTAssertEqual(machine.phase, .listening)
        XCTAssertNotEqual(first, second)
        XCTAssertFalse(machine.beginSpeaking(for: first), "The first meal's reply must not take the mic back")
        XCTAssertEqual(machine.phase, .listening)
    }

    func testInterruptWhileSpeakingStartsAnotherListen() {
        var machine = VoiceTurnMachine()
        let spoken = machine.beginListening()
        machine.beginProcessing()
        XCTAssertTrue(machine.beginSpeaking(for: spoken))

        let next = machine.interruptSpeaking()
        XCTAssertEqual(machine.phase, .listening)
        XCTAssertNotEqual(spoken, next)
        XCTAssertFalse(machine.beginSpeaking(for: spoken))
        XCTAssertEqual(machine.phase, .listening)
    }

    func testRecognizerErrorRecoversToIdleAndListensAgain() {
        var machine = VoiceTurnMachine()
        _ = machine.beginListening()
        machine.recoverFromRecognizerError()
        XCTAssertEqual(machine.phase, .idle)

        let again = machine.beginListening()
        XCTAssertEqual(machine.phase, .listening)
        XCTAssertGreaterThan(again, 0)
        machine.beginProcessing()
        machine.recoverFromRecognizerError()
        XCTAssertEqual(machine.phase, .idle)
        _ = machine.beginListening()
        XCTAssertEqual(machine.phase, .listening)
    }

    func testTimeoutResetsAndAllowsTheNextMeal() {
        var machine = VoiceTurnMachine()
        let stuck = machine.beginListening()
        machine.timedOut()
        XCTAssertEqual(machine.phase, .idle)
        XCTAssertFalse(machine.beginSpeaking(for: stuck))
        _ = machine.beginListening()
        XCTAssertEqual(machine.phase, .listening)
    }
}

final class FoodIconMapperTests: XCTestCase {
    func testKnownFoodsGetTheirOwnIcons() {
        XCTAssertEqual(FoodIconMapper.badge(for: "Raw Honey").category, .honey)
        XCTAssertEqual(FoodIconMapper.badge(for: "Raw Honey").emoji, "🍯")
        XCTAssertEqual(FoodIconMapper.badge(for: "broccoli").category, .vegetable)
        XCTAssertEqual(FoodIconMapper.badge(for: "chicken breast").category, .chicken)
        XCTAssertEqual(FoodIconMapper.badge(for: "Protein Bite").category, .protein)
        XCTAssertEqual(FoodIconMapper.badge(for: "Quest bar").category, .protein)
    }

    func testUnknownFoodUsesThePlate() {
        let badge = FoodIconMapper.badge(for: "mystery goo")
        XCTAssertEqual(badge.category, .plate)
        XCTAssertEqual(badge.emoji, "🍽️")
    }

    func testOldLogRowDecodesWithoutAnImageURL() throws {
        let json = """
        {"name":"Raw Honey","calories":64,"protein_g":0,"carbs_g":17,"fat_g":0}
        """.data(using: .utf8)!
        let meal = try JSONDecoder().decode(MealPayload.self, from: json)
        XCTAssertNil(meal.imageURL)
        XCTAssertEqual(meal.name, "Raw Honey")
        XCTAssertEqual(meal.calories, 64, accuracy: 0.1)
        XCTAssertEqual(meal.fiberG, 0, accuracy: 0.1)
    }
}

final class LarryFridayReminderTests: XCTestCase {
    func testNextFridayIs713AndLaterFridaysStayAWeekApart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let wednesday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: 15))!
        let first = LarryFridayReminder.nextFriday713(from: wednesday, calendar: calendar)
        XCTAssertGreaterThan(first, wednesday)
        XCTAssertEqual(calendar.component(.weekday, from: first), 6)
        XCTAssertEqual(calendar.component(.hour, from: first), 19)
        XCTAssertEqual(calendar.component(.minute, from: first), 13)

        let after = calendar.date(byAdding: .hour, value: 2, to: first)!
        let following = LarryFridayReminder.nextFriday713(from: after, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.day], from: first, to: following).day, 7)

        let slots = LarryFridayReminder.slots(from: wednesday, calendar: calendar, count: 8)
        XCTAssertEqual(slots.count, 8)
        XCTAssertEqual(Set(slots.map(\.identifier)).count, 8)
        let again = LarryFridayReminder.slots(from: wednesday, calendar: calendar, count: 8)
        XCTAssertEqual(slots.map(\.identifier), again.map(\.identifier))
        XCTAssertEqual(slots[0].body, "Thinking 'bout drinking this weekend and getting bloated like a little bitch?")
        XCTAssertEqual(slots[1].body, "Are you just gonna blow all your gains on booze this weekend? Okay, little buddy!")
        XCTAssertTrue(slots[0].identifier.hasPrefix("larry.friday."))
    }
}

final class FaceToFaceScreenTests: XCTestCase {
    func testStageRestsOnTheFullBodyYellWithShortStickers() {
        XCTAssertEqual(StageLarry.restingPose, .yell)
        XCTAssertEqual(StageLarry.restingPose.rawValue, "LarryVoiceYell")
        XCTAssertTrue(StageLarry.restingPose.isNegative)
        XCTAssertEqual(StageLarry.listenCycle, [.yell, .scowl, .pointing])
        XCTAssertEqual(StageLarry.stickerLine(turn: 0), "NO DESSERT!")
        XCTAssertEqual(StageLarry.stickerLine(turn: StageLarry.stickerLines.count), "NO DESSERT!")
        for line in StageLarry.stickerLines + QuickAddPicker.reactions {
            XCTAssertFalse(line.contains("—"))
            XCTAssertFalse(line.contains("–"))
        }
        for line in StageLarry.stickerLines {
            XCTAssertLessThanOrEqual(line.count, 18)
        }
        XCTAssertEqual(StageLarry.stageHeight(forSafeHeight: 778), 778 * StageLarry.stageShare, accuracy: 0.5)
        XCTAssertEqual(StageLarry.stageHeight(forSafeHeight: 2000), 330)
    }

    func testChipSumsEveryRowFromTheSameLog() {
        let summed = StageChipMath.aggregate(
            names: ["1 Burger", "1 Burger"],
            calories: [500, 600],
            protein: [30, 36]
        )
        XCTAssertEqual(summed.calories, 1100, accuracy: 0.01)
        XCTAssertEqual(summed.protein, 66, accuracy: 0.01)
        XCTAssertEqual(summed.name, "1 Burger, 1 Burger")
        XCTAssertFalse(StageChipMath.includesEveryRow(found: 1, expected: 2))
        XCTAssertTrue(StageChipMath.includesEveryRow(found: 2, expected: 2))
        XCTAssertFalse(summed.name.contains("—"))
    }

    func testStageCalorieAndChipCopy() {
        let eaten = 1300.formatted(.number.grouping(.automatic))
        let goal = 2219.formatted(.number.grouping(.automatic))
        XCTAssertEqual(StageLogCopy.calorieProgress(eaten: 1300, goal: 2219), "\(eaten) / \(goal) cal")
        XCTAssertEqual(StageLogCopy.protein(grams: 62), "\(62.formatted(.number.grouping(.automatic)))g protein")
        XCTAssertEqual(
            StageLogCopy.chipDetail(calories: 1300, protein: 62),
            "\(eaten) cal  \(62.formatted(.number.grouping(.automatic)))g protein"
        )
        let line = StageLogCopy.calorieProgress(eaten: 1300, goal: 2219)
        XCTAssertFalse(line.contains("—"))
        XCTAssertFalse(line.contains("–"))
    }
}

final class QuickAddPickerTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 18))!
    }

    private func at(daysAgo: Int, hour: Int) -> Date {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!
        return calendar.date(byAdding: .hour, value: hour, to: day)!
    }

    func testYesterdayComesFirstInTheOrderEaten() {
        let picked = QuickAddPicker.pick(from: [
            QuickAddSource(name: "Chicken bowl", calories: 650, proteinG: 45, loggedAt: at(daysAgo: 1, hour: 12)),
            QuickAddSource(name: "Eggs", calories: 140, proteinG: 12, loggedAt: at(daysAgo: 1, hour: 8)),
            QuickAddSource(name: "Protein shake", calories: 160, proteinG: 30, loggedAt: at(daysAgo: 3, hour: 9)),
            QuickAddSource(name: "Protein shake", calories: 160, proteinG: 30, loggedAt: at(daysAgo: 4, hour: 9)),
        ], now: now, calendar: calendar)
        XCTAssertEqual(picked.map(\.name), ["Eggs", "Chicken bowl", "Protein shake"])
    }

    func testFrequentFoodsRankByCountThenRecencyAndUseTheLatestMacros() {
        let picked = QuickAddPicker.pick(from: [
            QuickAddSource(name: "Oatmeal", calories: 300, proteinG: 10, loggedAt: at(daysAgo: 2, hour: 8)),
            QuickAddSource(name: "Shrimp, Rice", calories: 330, proteinG: 28, loggedAt: at(daysAgo: 3, hour: 19)),
            QuickAddSource(name: "Shrimp, Rice", calories: 350, proteinG: 30, loggedAt: at(daysAgo: 2, hour: 19)),
            QuickAddSource(name: "Banana", calories: 105, proteinG: 1, loggedAt: at(daysAgo: 5, hour: 15)),
        ], now: now, calendar: calendar)
        XCTAssertEqual(picked.map(\.name), ["Shrimp, Rice", "Oatmeal", "Banana"])
        XCTAssertEqual(picked[0].calories, 350, accuracy: 0.01)
        XCTAssertEqual(picked[0].proteinG, 30, accuracy: 0.01)
    }

    func testDedupesByNameIgnoringCaseAndSpacesAcrossYesterdayAndFrequent() {
        let picked = QuickAddPicker.pick(from: [
            QuickAddSource(name: "Protein Shake", calories: 160, proteinG: 30, loggedAt: at(daysAgo: 1, hour: 9)),
            QuickAddSource(name: "protein  shake", calories: 170, proteinG: 31, loggedAt: at(daysAgo: 2, hour: 9)),
            QuickAddSource(name: " PROTEIN SHAKE ", calories: 165, proteinG: 30, loggedAt: at(daysAgo: 3, hour: 9)),
            QuickAddSource(name: "Protein shake", calories: 160, proteinG: 30, loggedAt: at(daysAgo: 1, hour: 20)),
        ], now: now, calendar: calendar)
        XCTAssertEqual(picked.count, 1)
        XCTAssertEqual(picked[0].name, "Protein Shake")
        XCTAssertEqual(picked[0].calories, 160, accuracy: 0.01)
    }

    func testSkipsOldZeroCalorieAndBlankRowsAndCapsAtEight() {
        var sources = [
            QuickAddSource(name: "Ancient pizza", calories: 800, proteinG: 30, loggedAt: at(daysAgo: 9, hour: 19)),
            QuickAddSource(name: "Water", calories: 0, proteinG: 0, loggedAt: at(daysAgo: 1, hour: 10)),
            QuickAddSource(name: "   ", calories: 200, proteinG: 5, loggedAt: at(daysAgo: 1, hour: 11)),
        ]
        for i in 0..<12 {
            sources.append(QuickAddSource(name: "Food \(i)", calories: Double(100 + i), proteinG: 5, loggedAt: at(daysAgo: 2 + i % 4, hour: 10)))
        }
        let picked = QuickAddPicker.pick(from: sources, now: now, calendar: calendar)
        XCTAssertEqual(picked.count, QuickAddPicker.limit)
        XCTAssertFalse(picked.contains { $0.name == "Ancient pizza" || $0.name == "Water" })
        XCTAssertFalse(picked.contains { $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    func testTodaysMealsCountTowardFrequentButYesterdayStillLeads() {
        let picked = QuickAddPicker.pick(from: [
            QuickAddSource(name: "Coffee with milk", calories: 60, proteinG: 3, loggedAt: at(daysAgo: 0, hour: 7)),
            QuickAddSource(name: "Coffee with milk", calories: 60, proteinG: 3, loggedAt: at(daysAgo: 0, hour: 13)),
            QuickAddSource(name: "Turkey sandwich", calories: 480, proteinG: 32, loggedAt: at(daysAgo: 1, hour: 12)),
        ], now: now, calendar: calendar)
        XCTAssertEqual(picked.map(\.name), ["Turkey sandwich", "Coffee with milk"])
    }

    func testCopiedMealKeepsTheSameMacrosAndIsNotAnEstimate() {
        let food = QuickAddFood(key: "shrimp, rice", name: "Shrimp, Rice", calories: 330, proteinG: 28, carbsG: 40, fatG: 4)
        let meal = QuickAddPicker.makeMeal(from: food, at: now)
        XCTAssertEqual(meal.name, "Shrimp, Rice")
        XCTAssertEqual(meal.calories, 330, accuracy: 0.01)
        XCTAssertEqual(meal.proteinG, 28, accuracy: 0.01)
        XCTAssertEqual(meal.carbsG, 40, accuracy: 0.01)
        XCTAssertEqual(meal.fatG, 4, accuracy: 0.01)
        XCTAssertEqual(meal.loggedAt, now)
        XCTAssertFalse(meal.isEstimate)
        XCTAssertEqual(meal.nutritionSource, "quick_add")
        XCTAssertEqual(QuickAddPicker.chipLabel(food), "330 cal")
    }
}

final class LarryBudgetNoteTests: XCTestCase {
    func testNoteCarriesTheSameRemainingAsTheTopLine() {
        let goal = MacroGoalPayload(calories: 2306, proteinG: 165, carbsG: 230, fatG: 70)
        let consumed = MacroTotals(calories: 1120, proteinG: 96, carbsG: 120, fatG: 40)
        let note = LarryBudgetNote.text(consumed: consumed, goal: goal) ?? ""
        let remaining = 1186.formatted(.number.grouping(.automatic))
        XCTAssertTrue(note.contains("Remaining today: \(remaining) cal"), note)
        XCTAssertTrue(note.contains("69 g protein still to eat"), note)
        XCTAssertTrue(note.contains("\(1120.formatted(.number.grouping(.automatic))) cal and 96 g protein"), note)
        XCTAssertFalse(note.contains("373"))
        XCTAssertFalse(note.contains("—"))
        XCTAssertFalse(note.contains("–"))
    }

    func testNoteSaysOverWhenPastTheTarget() {
        let goal = MacroGoalPayload(calories: 2000, proteinG: 150, carbsG: 200, fatG: 60)
        let consumed = MacroTotals(calories: 2250, proteinG: 160, carbsG: 210, fatG: 80)
        let note = LarryBudgetNote.text(consumed: consumed, goal: goal) ?? ""
        XCTAssertTrue(note.contains("Over today's target by 250 cal"), note)
        XCTAssertTrue(note.contains("protein target already beaten by 10 g"), note)
    }

    func testNoGoalMeansNoNote() {
        XCTAssertNil(LarryBudgetNote.text(consumed: MacroTotals(calories: 100, proteinG: 5, carbsG: 10, fatG: 2), goal: nil))
    }
}

final class LarryDrillSergeantTests: XCTestCase {
    func testFatLardLineIsInTheRotation() {
        XCTAssertTrue(LarryDrillSergeant.roasts.contains(
            "Tired of being a fat lard? Abs are built in the kitchen, bitch!"
        ))
        XCTAssertTrue(LarryDrillSergeant.roasts.contains(
            "Are you just gonna blow all your gains on booze this weekend? Okay, little buddy!"
        ))
    }

    func testAPlainReplyKeepsTheCaloriesInFront() {
        let meal = MealPayload(name: "Raw Honey", calories: 64, proteinG: 0, carbsG: 17, fatG: 0)
        let reply = spoken(meal)
        XCTAssertTrue(reply.contains("Raw Honey"))
        XCTAssertTrue(reply.contains("64"))
        XCTAssertTrue(reply.hasPrefix("Logged"))
    }

    private func spoken(_ meal: MealPayload) -> String {
        let cal = Int(meal.calories.rounded())
        let protein = Int(meal.proteinG.rounded())
        let facts = "Logged it, baby. \(meal.name), about \(cal) calories and \(protein) grams of protein."
        return facts + LarryDrillSergeant.suffix(for: meal.name, calories: meal.calories)
    }
}

final class LogAgainCopyTests: XCTestCase {
    func testStoredBrandBecomesTheSmallLine() {
        let lines = LogAgainCopy.lines(name: "Crunchy Roasted Edamame", brand: "The Only Bean")
        XCTAssertEqual(lines, LogAgainCopy.Lines(brand: "The Only Bean", title: "Crunchy Roasted Edamame"))
    }

    func testBrandPrefixIsRemovedFromTheName() {
        let lines = LogAgainCopy.lines(name: "Levels Protein Powder", brand: "Levels")
        XCTAssertEqual(lines.brand, "Levels")
        XCTAssertEqual(lines.title, "Protein Powder")
        let same = LogAgainCopy.lines(name: "Levels", brand: "Levels")
        XCTAssertEqual(same.title, "Levels")
    }

    func testCommaNamesSplitIntoBrandAndProduct() {
        let lines = LogAgainCopy.lines(name: "The Only Bean, Crunchy Roasted Edamame", brand: nil)
        XCTAssertEqual(lines, LogAgainCopy.Lines(brand: "The Only Bean", title: "Crunchy Roasted Edamame"))
    }

    func testPlainAndDescriptiveCommaNamesStayWhole() {
        XCTAssertEqual(LogAgainCopy.lines(name: "Greek Yogurt Bowl", brand: "  "), LogAgainCopy.Lines(brand: nil, title: "Greek Yogurt Bowl"))
        let eggs = LogAgainCopy.lines(name: "2 eggs, scrambled", brand: nil)
        XCTAssertNil(eggs.brand)
        XCTAssertEqual(eggs.title, "2 eggs, scrambled")
    }

    func testMacroLineFormatting() {
        XCTAssertEqual(LogAgainCopy.calories(120), "120 cal")
        XCTAssertEqual(LogAgainCopy.calories(1234.4), "1,234 cal")
        XCTAssertEqual(LogAgainCopy.protein(14.2), "14g protein")
    }

    func testSmallPhonesShowTwoCards() {
        XCTAssertEqual(LogAgainCopy.cardLimit(forScreenHeight: 667), 2)
        XCTAssertEqual(LogAgainCopy.cardLimit(forScreenHeight: 844), 2)
        XCTAssertEqual(LogAgainCopy.cardLimit(forScreenHeight: 956), 3)
    }
}
