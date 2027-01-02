import Foundation
import XCTest
@testable import FunFitnessTrainer

private actor BarcodeTestRecorder {
    var calls: [String] = []
    func add(_ call: String) { calls.append(call) }
}

final class BarcodeNutritionTests: XCTestCase {
    private static let fixtureJSON = #"""
{"fitEmpty": {"brands": "FITCRUNCH", "code": "85199446", "product_name": "Chocolate Peanut Butter High Protein Baked Bar"}, "fitGood": {"brands": "Chef Robert Irvine's", "code": "0839138003009", "ecoscore_tags": ["unknown"], "nutriments": {"carbohydrates_100g": 30.4347826086957, "carbohydrates_serving": 14, "energy-kcal_100g": 413.04347826087, "energy-kcal_serving": 190, "energy_100g": 1728, "energy_serving": 795, "fat_100g": 17.3913043478261, "fat_serving": 8, "fiber_100g": 2.17391304347826, "fiber_serving": 1, "proteins_100g": 34.7826086956522, "proteins_serving": 16}, "nutrition_data": "on", "nutrition_data_per": "100g", "nutrition_data_prepared_per": "100g", "product_name": "Fit Crunch Bar Chocolate Peanut Butter", "serving_quantity": 46, "serving_size": "1.0 portion (46.0 g)"}, "truBad": {"brands": "TRUBAR", "categories_tags": ["en:snacks", "en:sweet-snacks", "en:bars", "en:protein-bars"], "code": "0859146006175", "nutriments": {"carbohydrates_100g": 24, "carbohydrates_serving": 12, "energy-kcal_100g": 190, "energy-kcal_serving": 95, "energy-kj_100g": 1012, "energy-kj_serving": 506, "energy_100g": 1012, "energy_serving": 506, "fat_100g": 8, "fat_serving": 4, "fiber_100g": 13, "fiber_serving": 6.5, "proteins_100g": 12, "proteins_serving": 6}, "nutrition_data": "on", "nutrition_data_per": "100g", "nutrition_data_prepared_per": "100g", "product_name": "TRUBAR\tProtein Bar, Oh Oh Cookie Dough", "serving_quantity": 50, "serving_size": "1 bar (50 g)"}, "truGood": {"brands": "trubar", "categories_tags": ["en:snacks", "en:sweet-snacks", "en:dietary-supplements", "en:bars", "en:bodybuilding-supplements", "en:protein-bars"], "code": "0859146006830", "nutriments": {"carbohydrates_100g": 46, "carbohydrates_serving": 23, "energy-kcal_100g": 380, "energy-kcal_serving": 190, "energy-kj_100g": 2048, "energy-kj_serving": 1020, "energy_100g": 2048, "energy_serving": 1020, "fat_100g": 18, "fat_serving": 9, "fiber_100g": 24, "fiber_serving": 12, "proteins_100g": 24, "proteins_serving": 12}, "nutrition_data": "on", "nutrition_data_per": "100g", "nutrition_data_prepared_per": "100g", "product_name": "TRUBAR\tProtein Bar, Oh Oh Cookie Dough", "serving_quantity": 50, "serving_size": "50g"}}
"""#

    private func fixture(_ key: String) -> BarcodeProductResult {
        let all = try! JSONSerialization.jsonObject(with: Data(Self.fixtureJSON.utf8)) as! [String: Any]
        let product = all[key] as! [String: Any]
        return OpenFoodFactsService.parseProduct(product, barcode: product["code"] as! String)!
    }

    private func parse(_ product: [String: Any], code: String = "839138003009") -> BarcodeProductResult {
        OpenFoodFactsService.parseProduct(product, barcode: code)!
    }

    private var iq: BarcodeProductResult {
        parse([
            "product_name": "IQ Bar Chocolate Sea Salt",
            "brands": "IQBAR",
            "serving_size": "1 bar (45 g)",
            "serving_quantity": 45,
            "nutriments": [
                "energy-kcal_serving": 180,
                "proteins_serving": 12,
                "carbohydrates_serving": 17,
                "fat_serving": 10,
                "fiber_serving": 8
            ] as [String: Any]
        ], code: "850004554869")
    }

    private func resolver(
        products: [String: BarcodeProductResult] = [:],
        search: [BarcodeProductResult] = [],
        estimate: MealPayload? = nil,
        timeoutCode: String? = nil,
        allTimeout: Bool = false,
        recorder: BarcodeTestRecorder = BarcodeTestRecorder()
    ) -> BarcodeNutritionResolver {
        BarcodeNutritionResolver(
            product: { code, _ in
                await recorder.add("product:" + code)
                if allTimeout { throw URLError(.timedOut) }
                if code == timeoutCode {
                    try await Task.sleep(nanoseconds: 5_000_000_000)
                }
                return products[code]
            },
            search: { query in
                await recorder.add("search:" + query)
                return search
            },
            estimate: { query in
                await recorder.add("estimate:" + query)
                return estimate
            },
            timeout: timeoutCode == nil ? 1 : 0.08
        )
    }

    private var estimatedFit: MealPayload {
        MealPayload(name: "FitCrunch Chocolate Peanut Butter", calories: 190,
                    proteinG: 16, carbsG: 14, fatG: 8)
    }

    func testFitCrunchMissingNutritionIsUnknown() {
        let p = fixture("fitEmpty")
        XCTAssertEqual(p.name, "FITCRUNCH, Chocolate Peanut Butter High Protein Baked Bar")
        XCTAssertEqual(p.nutrition.missing, ["Calories", "Protein", "Carbs", "Fat"])
        XCTAssertTrue(BarcodeNutritionChecks.needsZeroConfirmation(
            name: p.name, calories: 0, protein: 0, carbs: 0, fat: 0
        ))
    }

    func testFitCrunchShortCodeFallsBackToMatchingProductName() async throws {
        let recorder = BarcodeTestRecorder()
        let good = fixture("fitGood")
        XCTAssertTrue(BarcodeNutritionResolver.usable(good))
        let wrongFlavor = parse([
            "product_name": "FitCrunch Peanut Butter Cookie Bar",
            "brands": "FITCRUNCH",
            "serving_size": "46 g",
            "nutriments": ["energy-kcal_serving": 200, "proteins_serving": 16,
                           "carbohydrates_serving": 16, "fat_serving": 8] as [String: Any]
        ], code: "839138001234")
        let r = resolver(
            products: ["85199446": fixture("fitEmpty")],
            search: [fixture("fitEmpty"), wrongFlavor, good],
            estimate: estimatedFit,
            recorder: recorder
        )
        let result = try await r.resolve(barcode: "85199446")
        XCTAssertEqual(result.barcode, "85199446")
        XCTAssertEqual(result.perServing.calories, 190, accuracy: 0.01)
        XCTAssertEqual(result.perServing.proteinG, 16, accuracy: 0.01)
        XCTAssertEqual(result.perServing.carbsG, 14, accuracy: 0.01)
        XCTAssertEqual(result.perServing.fatG, 8, accuracy: 0.01)
        XCTAssertEqual(result.nutrition.source, .nameSearch)
        XCTAssertEqual(result.nutrition.matchedBarcode, "0839138003009")
        XCTAssertTrue(result.nutrition.isComplete)
        XCTAssertFalse(result.payload().isLabelBacked)
        let calls = await recorder.calls
        XCTAssertFalse(calls.contains { $0.hasPrefix("estimate:") })
        XCTAssertFalse(calls.contains("product:839138003009"))
    }

    func testEmptyNutritionUsesServerEstimateWhenSearchFails() async throws {
        let recorder = BarcodeTestRecorder()
        var p = fixture("fitEmpty")
        p.details?.missing = ["Calories", "Protein", "Carbs", "Fat"]
        let r = resolver(products: ["85199446": p], estimate: estimatedFit, recorder: recorder)
        let result = try await r.resolve(barcode: "85199446")
        XCTAssertEqual(result.nutrition.source, .estimate)
        XCTAssertEqual(result.perServing.calories, 190)
        XCTAssertEqual(result.payload().source, .genericEstimate)
        XCTAssertTrue(result.sourceNote.contains("Estimated by Larry"))
        let calls = await recorder.calls
        XCTAssertTrue(calls.contains { $0.hasPrefix("estimate:") && $0.contains("FITCRUNCH") })
    }

    func testAllFallbacksFailLeavesNutritionUnknown() async throws {
        let r = resolver(
            products: ["85199446": fixture("fitEmpty")],
            estimate: MealPayload(name: "Unknown", calories: 0, proteinG: 0, carbsG: 0, fatG: 0)
        )
        let result = try await r.resolve(barcode: "85199446")
        XCTAssertEqual(result.nutrition.source, .unknown)
        XCTAssertFalse(result.nutrition.isComplete)
        XCTAssertTrue(result.nutrition.missing.contains("Calories"))
    }

    func testAlternateBarcodePrecedesNameSearch() async throws {
        let recorder = BarcodeTestRecorder()
        var empty = fixture("fitGood")
        empty = fixture("fitEmpty").replacing()
        var emptyDetails = empty.details!
        emptyDetails.missing = ["Calories", "Protein", "Carbs", "Fat"]
        empty.details = emptyDetails
        let good = fixture("fitGood")
        let r = resolver(
            products: ["839138003009": empty, "0839138003009": good],
            search: [good], estimate: estimatedFit, recorder: recorder
        )
        let result = try await r.resolve(barcode: "839138003009")
        XCTAssertEqual(result.nutrition.source, .alternativeBarcode)
        XCTAssertEqual(result.perServing.calories, 190)
        let calls = await recorder.calls
        XCTAssertFalse(calls.contains { $0.hasPrefix("search:") })
    }

    func testTrubarBadRecordIsFlaggedAndCorrected() async throws {
        let bad = fixture("truBad")
        XCTAssertEqual(bad.perServing.calories, 95, accuracy: 0.01)
        XCTAssertTrue(bad.nutrition.suspicious)
        XCTAssertFalse(bad.nutrition.warnings.isEmpty)

        let good = fixture("truGood")
        let result = try await resolver(
            products: ["0859146006175": bad], search: [bad, good]
        ).resolve(barcode: "0859146006175")
        XCTAssertEqual(result.perServing.calories, 190, accuracy: 0.01)
        XCTAssertEqual(result.perServing.proteinG, 12, accuracy: 0.01)
        XCTAssertFalse(result.nutrition.warnings.isEmpty)
        XCTAssertFalse(result.nutrition.suspicious)

        let unresolved = try await resolver(products: ["0859146006175": bad])
            .resolve(barcode: "0859146006175")
        XCTAssertEqual(unresolved.nutrition.source, .unknown)
        XCTAssertTrue(unresolved.nutrition.suspicious)
    }

    func testTrubarGoodAndIQBarAreNotFlagged() async throws {
        let good = fixture("truGood")
        XCTAssertFalse(good.nutrition.suspicious)
        XCTAssertEqual(good.perServing.calories, 190, accuracy: 0.01)
        let bar = iq
        XCTAssertFalse(bar.nutrition.suspicious)
        let result = try await resolver(products: [bar.barcode: bar]).resolve(barcode: bar.barcode)
        XCTAssertEqual(result.perServing, MacroTotals(calories: 180, proteinG: 12, carbsG: 17, fatG: 10))
        XCTAssertEqual(result.sourceNote, "Data from Open Food Facts. Confirm before saving.")
        XCTAssertTrue(result.payload().isLabelBacked)
    }

    func testKilojoulesOnlyAreConverted() {
        let p = parse([
            "product_name": "FitCrunch Chocolate Peanut Butter",
            "serving_quantity": 46,
            "nutriments": [
                "energy-kj_100g": 190 * 4.184 * 100 / 46,
                "proteins_100g": 16 * 100 / 46.0,
                "carbohydrates_100g": 14 * 100 / 46.0,
                "fat_100g": 8 * 100 / 46.0
            ] as [String: Any]
        ])
        XCTAssertEqual(p.perServing.calories, 190, accuracy: 0.01)
        let serving = parse([
            "product_name": "Crackers",
            "serving_size": "30 g",
            "nutriments": ["energy_serving": 627.6, "proteins_serving": 3,
                           "carbohydrates_serving": 27, "fat_serving": 3] as [String: Any]
        ])
        XCTAssertEqual(serving.perServing.calories, 150, accuracy: 0.01)
    }

    func testPer100gUsesServingQuantity() {
        let p = parse([
            "product_name": "FITCRUNCH Chocolate Peanut Butter",
            "serving_quantity": "46",
            "nutrition_data_per": "100g",
            "nutriments": [
                "energy-kcal_100g": 413.04347826087,
                "proteins_100g": 34.7826086956522,
                "carbohydrates_100g": 30.4347826086957,
                "fat_100g": 17.3913043478261
            ] as [String: Any]
        ])
        XCTAssertEqual(p.perServing.calories, 190, accuracy: 0.01)
        XCTAssertFalse(p.nutrition.unknownServing)
        XCTAssertEqual(p.servingDescription, "46 g")
    }

    func testPer100gWithoutServingAsksForAmount() {
        let p = parse([
            "product_name": "Crackers",
            "nutriments": ["energy-kcal_100g": 450, "proteins_100g": 10,
                           "carbohydrates_100g": 65, "fat_100g": 16] as [String: Any]
        ])
        XCTAssertTrue(p.nutrition.unknownServing)
        XCTAssertEqual(p.servingDescription, "100 g")
        XCTAssertEqual(p.payload(servings: 0.5).calories, 225, accuracy: 0.01)
    }

    func testPartialServingValuesAreFilledFromOtherBasisOrMarkedUnknown() {
        let filled = parse([
            "product_name": "Crackers",
            "serving_quantity": 50,
            "nutriments": [
                "energy-kcal_serving": 200,
                "proteins_serving": 4,
                "carbohydrates_100g": 60,
                "fat_100g": 12
            ] as [String: Any]
        ])
        XCTAssertEqual(filled.perServing.carbsG, 30, accuracy: 0.01)
        XCTAssertEqual(filled.perServing.fatG, 6, accuracy: 0.01)
        XCTAssertTrue(filled.nutrition.isComplete)

        let partial = parse([
            "product_name": "Crackers",
            "serving_quantity": 50,
            "nutriments": ["energy-kcal_serving": 200, "proteins_serving": 4] as [String: Any]
        ])
        XCTAssertEqual(partial.nutrition.missing, ["Carbs", "Fat"])
    }

    func testUPCEExpansionForEveryPattern() {
        let cases = [
            ("04252614", "042100005264"),
            ("01234505", "012000003455"),
            ("01234514", "012100003454"),
            ("01234523", "012200003453"),
            ("01234531", "012300000451"),
            ("01234543", "012340000053"),
            ("01234558", "012345000058"),
            ("01234596", "012345000096"),
            ("11234555", "112345000055")
        ]
        for (short, full) in cases {
            XCTAssertEqual(BarcodeNormalization.expandUPCE(short), full, short)
            XCTAssertEqual(FoodPhotoLocalAnalysis.preferredScan([
                .init(raw: short, isUPCE: true)
            ]), full)
        }
        XCTAssertEqual(BarcodeNormalization.expandUPCE("425261"), "042100005264")
        XCTAssertNil(BarcodeNormalization.expandUPCE("85199446"))
        XCTAssertNil(BarcodeNormalization.expandUPCE("04252615"))
        XCTAssertTrue(BarcodeNormalization.allVariants(for: "04252614").contains("0042100005264"))
    }

    func testGTINVariants() {
        let variants = BarcodeNormalization.allVariants(for: "839138003009")
        XCTAssertEqual(Set(variants), Set(["839138003009", "0839138003009", "00839138003009"]))
        XCTAssertEqual(Set(BarcodeNormalization.allVariants(for: "00839138003009")), Set(variants))
    }

    func testScannerPrefersLongAndConfidentCodes() {
        let scan = FoodPhotoLocalAnalysis.preferredScan([
            .init(raw: "85199446", isUPCE: false, confidence: 1),
            .init(raw: "00839138003009", isUPCE: false, confidence: 0.8)
        ])
        XCTAssertEqual(scan, "00839138003009")
        XCTAssertEqual(FoodPhotoLocalAnalysis.preferredScan([
            .init(raw: "85199446", isUPCE: false, confidence: 0.4),
            .init(raw: "83199448", isUPCE: false, confidence: 0.9)
        ]), "83199448")
        XCTAssertNil(FoodPhotoLocalAnalysis.preferredScan([
            .init(raw: "https://example.com/promo/2027/1234567890123456", isUPCE: false)
        ]))
        XCTAssertEqual(FoodPhotoLocalAnalysis.preferredScan([
            .init(raw: "(01)00839138003009(10)ABC", isUPCE: false)
        ]), "00839138003009")
        XCTAssertEqual(FoodPhotoLocalAnalysis.barcodeDigits(in: [
            "85199446", "8 39138 00300 9"
        ]), "839138003009")
    }

    func testShortBarcodeWaitsForLongerBarcode() {
        let gate = BarcodeScanGate()
        XCTAssertEqual(gate.observe("85199446", now: 10), .wait)
        if case .delayed(let code, _) = gate.observe("85199446", now: 10.2) {
            XCTAssertEqual(code, "85199446")
        } else {
            XCTFail("A short code should wait for a longer retail barcode")
        }
        XCTAssertEqual(gate.observe("839138003009", now: 10.3), .accept("839138003009"))
        XCTAssertNil(gate.finishDelayed("85199446", generation: gate.currentGeneration()))

        let second = BarcodeScanGate()
        XCTAssertEqual(second.observe("85199446", now: 10), .wait)
        XCTAssertEqual(second.observe(nil, now: 10.2), .ignore)
        XCTAssertEqual(second.observe("85199446", now: 11), .wait)
        XCTAssertEqual(second.observe("85199446", now: 12), .accept("85199446"))

        let third = BarcodeScanGate()
        XCTAssertEqual(third.observe("839138003008", now: 10), .ignore)
        XCTAssertEqual(third.observe("839138003009", channel: "ocr", ocr: true, now: 10), .wait)
        XCTAssertEqual(third.observe("839138003009", channel: "ocr", ocr: true, now: 11), .accept("839138003009"))
    }

    func testTimeoutFallsBackToAlternateBarcode() async throws {
        let good = fixture("fitGood")
        let result = try await resolver(
            products: ["0839138003009": good],
            timeoutCode: "839138003009"
        ).resolve(barcode: "839138003009")
        XCTAssertEqual(result.perServing.calories, 190)
        XCTAssertEqual(result.nutrition.source, .alternativeBarcode)
        XCTAssertFalse(result.nutrition.warnings.isEmpty)
    }

    func testAllNetworkRequestsTimeOutWithoutSavingZeros() async throws {
        let result = try await resolver(allTimeout: true).resolve(barcode: "839138003009")
        XCTAssertEqual(result.nutrition.source, .unknown)
        XCTAssertEqual(result.nutrition.missing.count, 4)
        XCTAssertTrue(result.nutrition.warnings.contains { $0.contains("didn't respond") })
    }

    func testMacroMismatchAndAlcoholAndZeroCalorieDrinks() {
        let bad = parse([
            "product_name": "Crackers",
            "serving_size": "50 g",
            "nutriments": ["energy-kcal_serving": 500, "proteins_serving": 2,
                           "carbohydrates_serving": 20, "fat_serving": 2] as [String: Any]
        ])
        XCTAssertTrue(bad.nutrition.suspicious)

        let dish = parse([
            "product_name": "Crackers",
            "serving_size": "50 g",
            "nutriments": ["energy-kcal_serving": 100, "energy-kcal_100g": 400,
                           "proteins_serving": 2, "carbohydrates_serving": 16,
                           "fat_serving": 3] as [String: Any]
        ])
        XCTAssertTrue(dish.nutrition.suspicious)

        let vodka = BarcodeNutritionChecks.warnings(
            name: "Vodka soda", values: [97, 0, 0, 0], grams: nil
        )
        XCTAssertTrue(vodka.isEmpty)
        XCTAssertFalse(BarcodeNutritionChecks.needsZeroConfirmation(
            name: "Diet soda", calories: 0, protein: 0, carbs: 0, fat: 0
        ))
        XCTAssertTrue(BarcodeNutritionChecks.needsZeroConfirmation(
            name: "FitCrunch bar", calories: 0, protein: 0, carbs: 0, fat: 0
        ))
        let zeroBar = parse([
            "product_name": "FITCRUNCH protein bar",
            "nutriments": ["energy-kcal_serving": 0, "proteins_serving": 0,
                           "carbohydrates_serving": 0, "fat_serving": 0] as [String: Any]
        ])
        XCTAssertTrue(zeroBar.nutrition.isMissing)
    }

    func testUSDABarcodeScalesToServing() {
        let food: [String: Any] = [
            "description": "Chocolate peanut butter bar",
            "brandName": "FITCRUNCH",
            "servingSize": 46,
            "servingSizeUnit": "g",
            "foodNutrients": [
                ["nutrientId": 1008, "nutrientName": "Energy", "unitName": "KCAL", "value": 413.04347826087],
                ["nutrientId": 1003, "nutrientName": "Protein", "unitName": "G", "value": 34.7826086956522],
                ["nutrientId": 1005, "nutrientName": "Carbohydrate, by difference", "unitName": "G", "value": 30.4347826086957],
                ["nutrientId": 1004, "nutrientName": "Total lipid (fat)", "unitName": "G", "value": 17.3913043478261]
            ] as [[String: Any]]
        ]
        let p = USDAFoodDataService.parseUSDABarcode(food, barcode: "839138003009")
        XCTAssertEqual(p?.perServing.calories ?? 0, 190, accuracy: 0.01)
        XCTAssertEqual(p?.perServing.proteinG ?? 0, 16, accuracy: 0.01)
        XCTAssertEqual(p?.nutrition.source, .usda)
    }

    func testLabelPhotoReplacesUnknownNutrition() throws {
        let lines = [
            "Nutrition Facts", "Serving size 1 bar (46g)", "Calories 190",
            "Total Fat 8g", "Total Carbohydrate 14g", "Dietary Fiber 1g", "Protein 16g"
        ]
        let label = try XCTUnwrap(FoodPhotoLocalAnalysis.parseNutritionFacts(from: lines))
        let missing = BarcodeLabelReader.missingFields(lines: lines, label: label)
        XCTAssertTrue(missing.isEmpty)
        let p = BarcodeLabelReader.apply(label, to: fixture("fitEmpty"), missing: missing, serving: "1 bar (46g)")
        XCTAssertEqual(p.perServing.calories, 190)
        XCTAssertEqual(p.perServing.proteinG, 16)
        XCTAssertEqual(p.nutrition.source, .label)
        XCTAssertEqual(p.barcode, "85199446")
    }
}
