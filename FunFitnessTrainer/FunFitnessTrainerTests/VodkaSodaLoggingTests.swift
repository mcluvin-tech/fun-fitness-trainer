import XCTest
@testable import FunFitnessTrainer

/// Vodka soda used to be logged as regular soda (140 cal) or, with soda water, as plain water (0 cal).
final class VodkaSodaLoggingTests: XCTestCase {

    private func assertSpiritSoda(_ meal: MealPayload, calories: Double, quantity: Double, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let entries = meal.entriesForLogging()
        let total = entries.reduce(0) { $0 + $1.calories }
        XCTAssertEqual(total, calories, accuracy: 0.5, "\(label): calories. Entries: \(entries.map { "\($0.name) x\($0.quantity) \($0.calories)" })", file: file, line: line)
        XCTAssertEqual(entries.reduce(0) { $0 + $1.proteinG }, 0, accuracy: 0.01, "\(label): protein", file: file, line: line)
        XCTAssertEqual(entries.reduce(0) { $0 + $1.carbsG }, 0, accuracy: 0.01, "\(label): carbs", file: file, line: line)
        XCTAssertEqual(entries.reduce(0) { $0 + $1.fatG }, 0, accuracy: 0.01, "\(label): fat", file: file, line: line)
        let qty = entries.count == 1 ? entries[0].quantity : meal.quantity
        XCTAssertEqual(qty, quantity, accuracy: 0.01, "\(label): quantity", file: file, line: line)
    }

    func testThreeVodkaSodasOffline() {
        let meal = FoodAnalysisService.estimateOffline(from: "I just told larry I had three vodka sodas")
        assertSpiritSoda(meal, calories: 291, quantity: 3, "three vodka sodas")
    }

    func testThreeVodkaSodasPlain() {
        assertSpiritSoda(FoodAnalysisService.estimateOffline(from: "three vodka sodas"), calories: 291, quantity: 3, "three vodka sodas plain")
        assertSpiritSoda(FoodAnalysisService.estimateOffline(from: "I had 3 vodka sodas"), calories: 291, quantity: 3, "3 vodka sodas")
    }

    func testCoupleAndTimesQuantities() {
        assertSpiritSoda(FoodAnalysisService.estimateOffline(from: "I had a couple vodka sodas"), calories: 194, quantity: 2, "a couple vodka sodas")
        assertSpiritSoda(FoodAnalysisService.estimateOffline(from: "2x vodka soda"), calories: 194, quantity: 2, "2x vodka soda")
    }

    func testVodkaWithSodaWaterIsNotWater() {
        let meal = FoodAnalysisService.estimateOffline(from: "I had a vodka with soda water")
        assertSpiritSoda(meal, calories: 97, quantity: 1, "vodka with soda water")
        assertSpiritSoda(FoodAnalysisService.estimateOffline(from: "three vodkas with soda water"), calories: 291, quantity: 3, "three vodkas with soda water")
    }

    func testVodkaAndSodaStaysOneDrink() {
        assertSpiritSoda(FoodAnalysisService.estimateOffline(from: "I had two vodka and sodas"), calories: 194, quantity: 2, "two vodka and sodas")
    }

    func testRegularSodaIsStillSoda() {
        for phrase in ["soda", "I had a soda", "a can of soda"] {
            let meal = FoodAnalysisService.estimateOffline(from: phrase)
            XCTAssertGreaterThan(meal.calories, 100, "\(phrase) should still be regular soda. Got \(meal.calories)")
            XCTAssertGreaterThan(meal.carbsG, 20, "\(phrase) should keep soda carbs. Got \(meal.carbsG)")
            XCTAssertNil(StapleNutritionDatabase.spiritSodaEntry(for: phrase), "\(phrase) is not a spirit soda")
        }
        let water = FoodAnalysisService.estimateOffline(from: "a glass of water")
        XCTAssertEqual(water.calories, 0, accuracy: 0.5)
    }

    func testSavedMealCorrectsModelThatLoggedRegularSoda() async {
        MealEstimator.estimateForTests = { _ in
            MealPayload(
                name: "Soda",
                calories: 140,
                proteinG: 0,
                carbsG: 39,
                fatG: 0,
                lineItems: [MealLineItem(name: "Soda", calories: 140, proteinG: 0, carbsG: 39, fatG: 0, quantity: 1, unit: "can")],
                source: .genericEstimate,
                confidence: .medium
            )
        }
        defer { MealEstimator.estimateForTests = nil }
        let meal = await FoodAnalysisService.resolveSavedMeal(from: "I had three vodka sodas")
        assertSpiritSoda(meal, calories: 291, quantity: 3, "saved three vodka sodas")
    }
}
