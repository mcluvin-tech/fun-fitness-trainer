import Foundation
import XCTest
@testable import FunFitnessTrainer

/// Opt-in accuracy run. Skipped unless RUN_LOGGING_EVAL=1 (xcodebuild name TEST_RUNNER_RUN_LOGGING_EVAL).
/// Calls the same save decision and resolver CoachChatView.sendUser uses. Does not change that path.
final class LoggingAccuracyEvalTests: XCTestCase {
    func testMealEstimateModelIsGpt6Luna() {
        XCTAssertEqual(MealEstimateConfig.modelID, "gpt-6-luna")
    }

    func testFixtureFileHasTwentyFiveMeals() throws {
        let fixtures = try LoggingEvalFixture.load()
        XCTAssertEqual(fixtures.count, 25)
        XCTAssertEqual(fixtures.first?.id, 1)
        XCTAssertEqual(fixtures.first { $0.id == 24 }?.expectedItems, LoggingEvalFixture.ExpectedItems.none)
        XCTAssertTrue(fixtures.contains { $0.statedCalories && $0.referenceKcal == 100 })
    }

    func testArmACurrentPipelineWritesResults() async throws {
        try XCTSkipUnless(
            LoggingEvalFixture.isEnabled,
            "Set TEST_RUNNER_RUN_LOGGING_EVAL=1 to run arm A against USDA, the branded catalog, and the local table."
        )
        let fixtures = try LoggingEvalFixture.load()
        var rows: [[String: Any]] = []
        for fixture in fixtures {
            let commits = TrainerService.commitsFoodLog(fixture.utterance) || FoodLogIntent.describesEatenFood(fixture.utterance)
            let meal = commits ? await FoodAnalysisService.resolveSavedMeal(from: fixture.utterance) : MealPayload(name: "", calories: 0, proteinG: 0, carbsG: 0, fatG: 0, lineItems: [])
            let resolved = meal.entriesForLogging()
            let saved = commits ? resolved : []
            let totals = MacroTrackingEngine.recipeTotals(saved.map {
                MacroTotals(calories: $0.calories, proteinG: $0.proteinG, carbsG: $0.carbsG, fatG: $0.fatG)
            })
            let resolvedTotals = MacroTrackingEngine.recipeTotals(resolved.map {
                MacroTotals(calories: $0.calories, proteinG: $0.proteinG, carbsG: $0.carbsG, fatG: $0.fatG)
            })
            rows.append([
                "id": fixture.id,
                "utterance": fixture.utterance,
                "committed": commits,
                "kcal": saved.isEmpty ? 0 : totals.calories,
                "protein_g": saved.isEmpty ? 0 : totals.proteinG,
                "carbs_g": saved.isEmpty ? 0 : totals.carbsG,
                "fat_g": saved.isEmpty ? 0 : totals.fatG,
                "resolved_kcal": resolved.isEmpty ? 0 : resolvedTotals.calories,
                "items": saved.map { item -> [String: Any] in
                    [
                        "name": item.name,
                        "calories": item.calories,
                        "protein_g": item.proteinG,
                        "carbs_g": item.carbsG,
                        "fat_g": item.fatG,
                        "source": item.source.rawValue,
                    ]
                },
            ])
        }
        let payload: [String: Any] = [
            "arm": "A",
            "description": "resolveSavedMeal: \(MealEstimateConfig.modelID) estimate, or the offline table when that call fails.",
            "results": rows,
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        let url = LoggingEvalFixture.resultURL()
        try data.write(to: url)
        let line = "EVAL_RESULT_JSON=\(url.path)"
        print(line)
        fputs(line + "\n", stderr)
        XCTAssertEqual(rows.count, 25)
    }

    func testStatedCaloriesWinEvenWhenTheModelDisagrees() async {
        MealEstimator.estimateForTests = { _ in
            MealPayload(
                name: "Meal",
                calories: 900,
                proteinG: 40,
                carbsG: 80,
                fatG: 30,
                lineItems: [
                    MealLineItem(name: "Tikka masala", calories: 400, proteinG: 20, carbsG: 30, fatG: 18),
                    MealLineItem(name: "Ground beef", calories: 500, proteinG: 40, carbsG: 0, fatG: 35),
                ],
                source: .genericEstimate,
                confidence: .high
            )
        }
        defer { MealEstimator.estimateForTests = nil }
        let meal = await FoodAnalysisService.resolveSavedMeal(
            from: "240 calories of tikka masala plus a cup and a half of ground beef"
        )
        let tikka = meal.entriesForLogging().first { $0.name.lowercased().contains("tikka") }
        XCTAssertEqual(tikka?.calories ?? -1, 240, accuracy: 0.5)
        XCTAssertNotEqual(tikka?.calories ?? 0, 242, accuracy: 0.1)
        let beef = meal.entriesForLogging().first { $0.name.lowercased().contains("beef") }
        XCTAssertEqual(beef?.calories ?? -1, 500, accuracy: 0.5)
    }

    func testModelNumbersAreNotReplacedByTheTable() async {
        MealEstimator.estimateForTests = { _ in
            MealPayload(
                name: "Pad thai",
                calories: 940,
                proteinG: 28,
                carbsG: 120,
                fatG: 28,
                lineItems: [
                    MealLineItem(name: "Pad thai", calories: 940, proteinG: 28, carbsG: 120, fatG: 28),
                ],
                source: .genericEstimate,
                confidence: .high
            )
        }
        defer { MealEstimator.estimateForTests = nil }
        let meal = await FoodAnalysisService.resolveSavedMeal(from: "I had pad thai with chicken")
        XCTAssertEqual(meal.entriesForLogging().count, 1)
        XCTAssertEqual(meal.entriesForLogging().first?.calories ?? 0, 940, accuracy: 0.5)
        XCTAssertFalse(meal.entriesForLogging().contains { $0.name.lowercased() == "chicken" })
    }

    func testOfflineFallbackIsFlaggedWhenTheModelIsUnavailable() async {
        MealEstimator.estimateForTests = { _ in nil }
        defer { MealEstimator.estimateForTests = nil }
        let meal = await FoodAnalysisService.resolveSavedMeal(from: "I had one tablespoon of raw honey")
        XCTAssertEqual(meal.calories, 64, accuracy: 4)
        XCTAssertTrue(meal.assumptions.contains { $0.localizedCaseInsensitiveContains("offline estimate") })
        XCTAssertEqual(meal.confidence, .low)
        XCTAssertFalse(FoodAnalysisService.isUnidentifiedPlaceholder(meal))
    }
}

struct LoggingEvalFixture: Decodable {
    var id: Int
    var utterance: String
    var referenceKcal: Double
    var tolerance: Double
    var statedCalories: Bool
    var expectedItems: ExpectedItems

    enum ExpectedItems: Equatable {
        case count(Int)
        case none
    }

    enum CodingKeys: String, CodingKey {
        case id, utterance, tolerance
        case referenceKcal = "reference_kcal"
        case statedCalories = "stated_calories"
        case expectedItems = "expected_items"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        utterance = try container.decode(String.self, forKey: .utterance)
        referenceKcal = try container.decode(Double.self, forKey: .referenceKcal)
        tolerance = try container.decode(Double.self, forKey: .tolerance)
        statedCalories = try container.decode(Bool.self, forKey: .statedCalories)
        if let count = try? container.decode(Int.self, forKey: .expectedItems) {
            expectedItems = .count(count)
        } else {
            let text = try container.decode(String.self, forKey: .expectedItems)
            if text == "none" {
                expectedItems = .none
            } else if let count = Int(text) {
                expectedItems = .count(count)
            } else {
                throw DecodingError.dataCorruptedError(forKey: .expectedItems, in: container, debugDescription: text)
            }
        }
    }

    static var isEnabled: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["RUN_LOGGING_EVAL"] == "1" || env["TEST_RUNNER_RUN_LOGGING_EVAL"] == "1"
    }

    static func load() throws -> [LoggingEvalFixture] {
        let url = try fileURL()
        let data = try Data(contentsOf: url)
        let file = try JSONDecoder().decode(FixtureFile.self, from: data)
        return file.fixtures
    }

    static func resultURL() -> URL {
        let env = ProcessInfo.processInfo.environment
        if let path = env["LOGGING_EVAL_RESULT_PATH"] ?? env["TEST_RUNNER_LOGGING_EVAL_RESULT_PATH"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("logging-eval-arm-a.json")
    }

    private static func fileURL() throws -> URL {
        let bundle = Bundle(for: LoggingAccuracyEvalTests.self)
        if let url = bundle.url(forResource: "logging-eval", withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: "logging-eval", withExtension: "json") {
            return url
        }
        let env = ProcessInfo.processInfo.environment
        if let path = env["LOGGING_EVAL_FIXTURES"] ?? env["TEST_RUNNER_LOGGING_EVAL_FIXTURES"] {
            return URL(fileURLWithPath: path)
        }
        throw CocoaError(.fileNoSuchFile)
    }

    private struct FixtureFile: Decodable {
        var fixtures: [LoggingEvalFixture]
    }
}
