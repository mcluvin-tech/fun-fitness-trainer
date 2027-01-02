import Foundation

/// The meal estimator model. Must match OPENAI_CHAT_MODEL on the server.
enum MealEstimateConfig {
    static let modelID = "gpt-6-luna"
    static let timeout: TimeInterval = 15
}

/// Meal estimate from the chat model. The table is not applied here. A test hook skips the network.
enum MealEstimator {
    /// When set, the save path uses this instead of the network. Return nil to simulate a failure.
    static var estimateForTests: ((String) async -> MealPayload?)?

    static var allowNetworkEstimate: Bool {
        if estimateForTests != nil { return false }
        let env = ProcessInfo.processInfo.environment
        let eval = env["RUN_LOGGING_EVAL"] == "1" || env["TEST_RUNNER_RUN_LOGGING_EVAL"] == "1"
        if isRunningUnderXCTest && !eval { return false }
        return AppConfig.hasBackend
    }

    static func estimate(utterance: String) async -> MealPayload? {
        if let estimateForTests {
            return await estimateForTests(utterance)
        }
        guard allowNetworkEstimate else { return nil }
        let genericSpiritSoda = StapleNutritionDatabase.spiritSodaEntry(for: utterance) != nil
            && !BrandedFoodResolver.namesABrand(utterance)
        let hint: String?
        if genericSpiritSoda {
            hint = nil
        } else {
            hint = await brandHint(for: utterance)
        }
        var body: [String: Any] = [
            "utterance": utterance,
            "model": MealEstimateConfig.modelID,
        ]
        if let hint, !hint.isEmpty {
            body["brand_hint"] = hint
        }
        do {
            let data = try await SupabaseService.shared.invokeFunction(
                name: "estimate-meal",
                body: body,
                timeout: MealEstimateConfig.timeout,
                retries: 0
            )
            return meal(from: data)
        } catch {
            return nil
        }
    }

    /// One matched product, with its label serving written out. Never the whole staple table.
    static func brandHint(for utterance: String) async -> String? {
        let phrase = BrandedFoodResolver.correctedPhrase(utterance)
        guard BrandedFoodResolver.shouldSearchCatalog(phrase) else { return nil }
        guard let resolution = await BrandedFoodResolver.resolve(query: phrase), !resolution.needsConfirmation else {
            return nil
        }
        let hit = resolution.best
        let serving = hit.servingDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
        let servingText = (serving?.isEmpty == false) ? serving! : "1 serving"
        let brand = hit.brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let who = brand.isEmpty ? hit.name : "\(hit.name) by \(brand)"
        return "\(who) is \(Int(hit.perServing.calories.rounded())) kcal, \(Int(hit.perServing.proteinG.rounded())) g protein, \(Int(hit.perServing.carbsG.rounded())) g carbs, \(Int(hit.perServing.fatG.rounded())) g fat per \(servingText). Use this only for that product and scale it to the amount eaten."
    }

    private static func meal(from data: Data) -> MealPayload? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if json["error"] != nil { return nil }
        let items = (json["items"] as? [[String: Any]] ?? []).compactMap { row -> MealLineItem? in
            guard let name = row["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return MealLineItem(
                name: name,
                calories: number(row["calories"]),
                proteinG: number(row["protein_g"]),
                carbsG: number(row["carbs_g"]),
                fatG: number(row["fat_g"]),
                quantity: number(row["quantity"]),
                unit: row["unit"] as? String,
                source: MacroTrackingEngine.NutritionSource.genericEstimate.rawValue,
                confidence: MacroTrackingEngine.NutritionConfidence.high.rawValue
            )
        }
        if items.isEmpty { return nil }
        let calories = json["calories"].map { number($0) } ?? items.reduce(0) { $0 + $1.calories }
        let protein = json["protein_g"].map { number($0) } ?? items.reduce(0) { $0 + $1.proteinG }
        let carbs = json["carbs_g"].map { number($0) } ?? items.reduce(0) { $0 + $1.carbsG }
        let fat = json["fat_g"].map { number($0) } ?? items.reduce(0) { $0 + $1.fatG }
        return MealPayload(
            name: items.count == 1 ? items[0].name : "Meal",
            calories: calories,
            proteinG: protein,
            carbsG: carbs,
            fatG: fat,
            items: items.map(\.name),
            lineItems: items,
            quantity: items.count == 1 ? max(items[0].quantity ?? 1, 0.05) : 1,
            unit: items.count == 1 ? (items[0].unit ?? "serving") : "serving",
            source: .genericEstimate,
            confidence: .high
        )
    }

    private static func number(_ value: Any?) -> Double {
        if let number = value as? Double { return number }
        if let number = value as? Int { return Double(number) }
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String, let number = Double(text) { return number }
        return 0
    }

    private static var isRunningUnderXCTest: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestSessionIdentifier"] != nil
    }
}
