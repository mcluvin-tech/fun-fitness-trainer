import XCTest
@testable import FunFitnessTrainer

final class MealEditSheetTests: XCTestCase {
    func testBrandIsNotRepeatedInTitle() {
        let lines = MealNameParts.split(name: "Trubar, Trubar Protein Bar, Oh Oh Cookie Dough", brand: "Trubar")
        XCTAssertEqual(lines.brand, "Trubar")
        XCTAssertEqual(lines.title, "Protein Bar, Oh Oh Cookie Dough")
    }

    func testBrandPrefixIsStrippedFromTitle() {
        let lines = MealNameParts.split(name: "Quest, Quest Protein Bar", brand: "Quest")
        XCTAssertEqual(lines.brand, "Quest")
        XCTAssertEqual(lines.title, "Protein Bar")
    }

    func testCommaNameSplitsWithoutStoredBrand() {
        let lines = MealNameParts.split(name: "Chobani, Greek Yogurt", brand: nil)
        XCTAssertEqual(lines.brand, "Chobani")
        XCTAssertEqual(lines.title, "Greek Yogurt")
    }

    func testPlainNameHasNoBrand() {
        let lines = MealNameParts.split(name: "2 Eggs", brand: nil)
        XCTAssertNil(lines.brand)
        XCTAssertEqual(lines.title, "2 Eggs")
    }

    func testStoredNameDoesNotDuplicateBrand() {
        XCTAssertEqual(MealNameParts.storedName(brand: "Trubar", title: "Trubar Protein Bar"), "Trubar Protein Bar")
        XCTAssertEqual(MealNameParts.storedName(brand: "Trubar", title: "Cookie Dough"), "Trubar, Cookie Dough")
        XCTAssertEqual(MealNameParts.storedName(brand: nil, title: "2 Eggs"), "2 Eggs")
    }

    func testOpenFoodFactsDoesNotPrefixBrandAlreadyInName() {
        let product: [String: Any] = [
            "product_name": "Trubar Protein Bar, Oh Oh Cookie Dough",
            "brands": "Trubar",
            "nutriments": ["energy-kcal_serving": 190, "proteins_serving": 12],
            "nutrition_data_per": "serving",
        ]
        let result = OpenFoodFactsService.parseProduct(product, barcode: "0859146006175")
        XCTAssertEqual(result?.name, "Trubar Protein Bar, Oh Oh Cookie Dough")
        XCTAssertEqual(result?.brand, "Trubar")
    }

    func testOpenFoodFactsStillPrefixesMissingBrand() {
        let product: [String: Any] = [
            "product_name": "Greek Yogurt",
            "brands": "Chobani",
            "nutriments": ["energy-kcal_serving": 120, "proteins_serving": 12],
            "nutrition_data_per": "serving",
        ]
        let result = OpenFoodFactsService.parseProduct(product, barcode: "1")
        XCTAssertEqual(result?.name, "Chobani, Greek Yogurt")
    }

    func testLarryRoastsLowProteinBar() {
        let line = MealLarryReaction.line(
            name: "Trubar, Trubar Protein Bar, Oh Oh Cookie Dough",
            calories: 95, proteinG: 6, carbsG: 12, fatG: 4
        )
        XCTAssertEqual(line, "6g of protein? That's a cookie in a gym costume.")
    }

    func testLarryPraisesHighProtein() {
        let line = MealLarryReaction.line(name: "Chicken breast", calories: 280, proteinG: 52, carbsG: 0, fatG: 6)
        XCTAssertTrue(line.hasPrefix("52g of protein. "), line)
        XCTAssertTrue(LarryQuoteBank.grudgingProtein.contains { line.hasSuffix($0) }, line)
        XCTAssertEqual(line, MealLarryReaction.line(name: "Chicken breast", calories: 280, proteinG: 52, carbsG: 0, fatG: 6))
    }

    func testLarryGrudgingProteinThresholds() {
        let samples: [(String, Double, Double, Bool)] = [
            ("Burger", 650, 20, true),
            ("Salmon", 800, 45, true),
            ("Greek yogurt", 100, 10, true),
            ("Cottage cheese", 150, 15, true),
            ("Rice bowl", 600, 19.9, false),
            ("Yogurt", 101, 10, false),
            ("Snack", 50, 9, false),
            ("Trubar protein bar", 95, 6, false),
            ("Vodka soda", 291, 0, false),
            ("Twinkie", 140, 20, false),
        ]
        for (name, calories, protein, expected) in samples {
            let line = MealLarryReaction.line(name: name, calories: calories, proteinG: protein, carbsG: 0, fatG: 0)
            XCTAssertEqual(LarryQuoteBank.grudgingProtein.contains { line.hasSuffix($0) }, expected, "\(name): \(line)")
        }
    }

    func testLarryGrudgingProteinPool() {
        let pool = LarryQuoteBank.grudgingProtein
        XCTAssertTrue((10...15).contains(pool.count))
        XCTAssertEqual(Set(pool).count, pool.count)
        XCTAssertTrue(pool.contains("Huh. Well, I suppose that beats being a little chud."))
        XCTAssertTrue(pool.contains("Fine. That's actual protein. Don't let it go to your head."))
        for category in [LarryReactionCategory.great, .good] {
            XCTAssertEqual(LarryQuoteBank.lines(for: category), pool)
        }
        for line in pool {
            XCTAssertFalse(line.contains("\u{2014}") || line.contains("\u{2013}"), line)
            XCTAssertEqual(LarryEmotion.fromReply(line), .skeptical, line)
            for cheer in ["hell yeah", "proud", "amazing", "building something", "keep the train"] {
                XCTAssertFalse(line.lowercased().contains(cheer), line)
            }
        }
        XCTAssertTrue(LarryDrillSergeant.roasts.contains("You wanna stop looking like a chud? EAT YOUR PROTEIN!"))
    }

    func testSavedProteinLogGetsGrudgingConfirmation() throws {
        let chicken = SavedLogConfirmation.Row(name: "Chicken breast", calories: 280, proteinG: 52, carbsG: 0, fatG: 6)
        let reply = try XCTUnwrap(SavedLogConfirmation.reply(for: [chicken]))
        XCTAssertTrue(reply.contains("280 calories"), reply)
        XCTAssertTrue(reply.contains("52 grams protein"), reply)
        XCTAssertTrue(LarryQuoteBank.grudgingProtein.contains { reply.hasSuffix($0) }, reply)
        XCTAssertEqual(reply, SavedLogConfirmation.reply(for: [chicken]))
        XCTAssertLessThanOrEqual(reply.split(whereSeparator: { $0.isWhitespace }).count, 40)

        let donut = SavedLogConfirmation.Row(name: "Donut", calories: 250, proteinG: 4, carbsG: 31, fatG: 14)
        let low = try XCTUnwrap(SavedLogConfirmation.reply(for: [donut]))
        XCTAssertTrue(low.hasSuffix("That's what's on the log."), low)
    }

    func testLarryRoastsBigCalories() {
        let line = MealLarryReaction.line(name: "Large Dinner", calories: 1400, proteinG: 60, carbsG: 120, fatG: 50)
        XCTAssertTrue(line.contains("1400 calories"), line)
    }

    func testLarryLinesHaveNoEmDashes() {
        let samples: [(String, Double, Double)] = [
            ("Trubar cookie", 95, 6), ("Chicken", 280, 52), ("Pizza", 800, 30),
            ("Dinner", 1400, 60), ("Water", 0, 0), ("Toast", 150, 4), ("Yogurt", 150, 15),
        ]
        for (name, cal, p) in samples {
            let line = MealLarryReaction.line(name: name, calories: cal, proteinG: p, carbsG: 0, fatG: 0)
            XCTAssertFalse(line.contains("\u{2014}") || line.contains("\u{2013}"), line)
            XCTAssertFalse(line.isEmpty)
        }
    }

    func testLarryUpdatesWhenServingsChange() {
        let one = MealLarryReaction.line(name: "Trubar cookie dough bar", calories: 95, proteinG: 6, carbsG: 12, fatG: 4)
        let four = MealLarryReaction.line(name: "Trubar cookie dough bar", calories: 380, proteinG: 24, carbsG: 48, fatG: 16)
        XCTAssertNotEqual(one, four)
    }

    func testServingLabelsUseFractions() {
        XCTAssertEqual(MealServingsMath.label(0.25), "\u{00BC}")
        XCTAssertEqual(MealServingsMath.label(0.5), "\u{00BD}")
        XCTAssertEqual(MealServingsMath.label(0.75), "\u{00BE}")
        XCTAssertEqual(MealServingsMath.label(1), "1")
        XCTAssertEqual(MealServingsMath.label(1.5), "1\u{00BD}")
        XCTAssertEqual(MealServingsMath.label(2), "2")
    }

    func testCustomServingParsing() {
        XCTAssertEqual(MealServingsMath.parse("1.25"), 1.25)
        XCTAssertEqual(MealServingsMath.parse("\u{00BD}"), 0.5)
        XCTAssertNil(MealServingsMath.parse("abc"))
        XCTAssertNil(MealServingsMath.parse("0"))
        XCTAssertEqual(MealServingsMath.clamp(50), 20)
    }

    func testMealSlotInference() {
        let cal = Calendar.current
        func at(_ hour: Int) -> Date {
            cal.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        }
        XCTAssertEqual(MealSlot.inferred(from: at(8)), .breakfast)
        XCTAssertEqual(MealSlot.inferred(from: at(12)), .lunch)
        XCTAssertEqual(MealSlot.inferred(from: at(19)), .dinner)
        XCTAssertEqual(MealSlot.inferred(from: at(15)), .snack)
        XCTAssertEqual(MealSlot.inferred(from: at(23)), .snack)
    }

    func testSourceTags() {
        XCTAssertEqual(MealSourceTag.tag(barcode: "123", hasPhoto: false, source: nil, isEstimate: false).text, "Barcode")
        XCTAssertEqual(MealSourceTag.tag(barcode: nil, hasPhoto: true, source: nil, isEstimate: true).text, "Photo")
        XCTAssertEqual(MealSourceTag.tag(barcode: nil, hasPhoto: false, source: nil, isEstimate: true).text, "Estimate")
    }

    @MainActor
    func testDraftScalesMacrosAndOnlyAppliesOnSave() throws {
        let meal = Meal(
            name: "Trubar, Trubar Protein Bar, Oh Oh Cookie Dough",
            calories: 95, proteinG: 6, carbsG: 12, fatG: 4,
            barcode: "0859146006175", quantity: 1, unit: "bar", brand: "Trubar"
        )
        var draft = MealEditDraft(meal: meal)
        draft.setServings(0.5)
        XCTAssertEqual(draft.calories, 47.5, accuracy: 0.01)
        XCTAssertEqual(draft.proteinG, 3, accuracy: 0.01)
        XCTAssertEqual(meal.calories, 95, "Editing the draft must not change the stored meal")
        XCTAssertEqual(meal.quantity, 1)

        draft.setServings(2)
        XCTAssertEqual(draft.calories, 190, accuracy: 0.01)
        XCTAssertEqual(draft.fatG, 8, accuracy: 0.01)

        draft.slot = .snack
        draft.apply(to: meal)
        XCTAssertEqual(meal.calories, 190, accuracy: 0.01)
        XCTAssertEqual(meal.quantity, 2)
        XCTAssertEqual(meal.mealType, "snack")
    }

    @MainActor
    func testDraftReplaceKeepsTimeAndMealType() {
        let when = Date(timeIntervalSince1970: 1_798_000_000)
        let meal = Meal(name: "Mystery bar", calories: 95, proteinG: 6, carbsG: 12, fatG: 4, loggedAt: when, quantity: 1)
        var draft = MealEditDraft(meal: meal)
        draft.slot = .lunch
        let payload = MealPayload(
            name: "Quest Bar", calories: 190, proteinG: 21, carbsG: 22, fatG: 8,
            barcode: "123", quantity: 1, brand: "Quest", source: .manufacturer, confidence: .high
        )
        draft.replace(with: payload, photo: nil)
        XCTAssertEqual(draft.loggedAt, when)
        XCTAssertEqual(draft.slot, .lunch)
        XCTAssertEqual(draft.proteinG, 21)
        XCTAssertEqual(draft.barcode, "123")
        XCTAssertEqual(draft.brand, "Quest")
    }
}
