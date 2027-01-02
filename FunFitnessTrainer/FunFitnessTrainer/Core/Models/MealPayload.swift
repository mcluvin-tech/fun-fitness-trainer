import Foundation
import SwiftData

/// One food item with its own macro estimate.
struct MealLineItem: Codable, Equatable, Sendable {
    var name: String
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    /// Grams of fiber when the user or a label stated it. Not a separate food.
    var fiberG: Double = 0
    var quantity: Double?
    var unit: String?
    var preparationState: String?
    var brand: String?
    var source: String?
    var confidence: String?
    /// 0–1 score from vision, when the model sent a number instead of high/medium/low.
    var visionConfidence: Double?

    enum CodingKeys: String, CodingKey {
        case name, calories, quantity, unit, brand, source, confidence
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
        case preparationState = "preparation_state"
        case preparation
        case visionConfidence = "vision_confidence"
    }

    init(
        name: String,
        calories: Double,
        proteinG: Double,
        carbsG: Double,
        fatG: Double,
        quantity: Double? = nil,
        unit: String? = nil,
        preparationState: String? = nil,
        brand: String? = nil,
        source: String? = nil,
        confidence: String? = nil,
        visionConfidence: Double? = nil,
        fiberG: Double = 0
    ) {
        self.name = name
        self.calories = calories
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.quantity = quantity
        self.unit = unit
        self.preparationState = preparationState
        self.brand = brand
        self.source = source
        self.confidence = confidence
        self.visionConfidence = visionConfidence
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        calories = FlexibleJSONNumber.double(c, .calories)
        proteinG = FlexibleJSONNumber.double(c, .proteinG)
        carbsG = FlexibleJSONNumber.double(c, .carbsG)
        fatG = FlexibleJSONNumber.double(c, .fatG)
        fiberG = FlexibleJSONNumber.optionalDouble(c, .fiberG) ?? 0
        quantity = FlexibleJSONNumber.optionalDouble(c, .quantity)
        unit = try c.decodeIfPresent(String.self, forKey: .unit)
        preparationState = try c.decodeIfPresent(String.self, forKey: .preparationState)
            ?? c.decodeIfPresent(String.self, forKey: .preparation)
        brand = try c.decodeIfPresent(String.self, forKey: .brand)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        if let text = try? c.decode(String.self, forKey: .confidence) {
            confidence = text
            visionConfidence = try c.decodeIfPresent(Double.self, forKey: .visionConfidence)
        } else if let score = try? c.decode(Double.self, forKey: .confidence) {
            visionConfidence = score
            confidence = MacroTrackingEngine.NutritionConfidence.fromVisionScore(score).rawValue
        } else {
            confidence = try c.decodeIfPresent(String.self, forKey: .confidence)
            visionConfidence = try c.decodeIfPresent(Double.self, forKey: .visionConfidence)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(calories, forKey: .calories)
        try c.encode(proteinG, forKey: .proteinG)
        try c.encode(carbsG, forKey: .carbsG)
        try c.encode(fatG, forKey: .fatG)
        if fiberG > 0 { try c.encode(fiberG, forKey: .fiberG) }
        try c.encodeIfPresent(quantity, forKey: .quantity)
        try c.encodeIfPresent(unit, forKey: .unit)
        try c.encodeIfPresent(preparationState, forKey: .preparationState)
        try c.encodeIfPresent(brand, forKey: .brand)
        try c.encodeIfPresent(source, forKey: .source)
        try c.encodeIfPresent(confidence, forKey: .confidence)
        try c.encodeIfPresent(visionConfidence, forKey: .visionConfidence)
    }
}

/// Macro estimate returned by Larry when logging food via voice or text.
struct MealPayload: Codable, Equatable, Sendable {
    var name: String
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    /// Grams of fiber the user stated. Zero when they did not mention fiber.
    var fiberG: Double
    /// Legacy string labels from the API (used to split one combined meal).
    var items: [String]
    /// Preferred: one entry per food with per-item macros.
    var lineItems: [MealLineItem]
    /// Set when macros come from Open Food Facts (barcode or name search).
    var barcode: String?
    /// Barcode product photo. Missing on logs saved before this field existed.
    var imageURL: String?
    var isLabelBacked: Bool
    var assumptions: [String]
    var quantity: Double
    var unit: String
    var preparationState: String?
    var brand: String?
    var source: MacroTrackingEngine.NutritionSource
    var confidence: MacroTrackingEngine.NutritionConfidence

    enum CodingKeys: String, CodingKey {
        case name, calories, items, quantity, unit, brand, source, confidence
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
        case lineItems = "line_items"
        case imageURL = "image_url"
        case preparationState = "preparation_state"
    }

    init(
        name: String,
        calories: Double,
        proteinG: Double,
        carbsG: Double,
        fatG: Double,
        fiberG: Double = 0,
        items: [String] = [],
        lineItems: [MealLineItem] = [],
        barcode: String? = nil,
        imageURL: String? = nil,
        isLabelBacked: Bool = false,
        assumptions: [String] = [],
        quantity: Double = 1,
        unit: String = "serving",
        preparationState: String? = nil,
        brand: String? = nil,
        source: MacroTrackingEngine.NutritionSource = .genericEstimate,
        confidence: MacroTrackingEngine.NutritionConfidence? = nil
    ) {
        self.name = name
        self.calories = calories
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.items = items
        self.lineItems = lineItems
        self.barcode = barcode
        self.imageURL = imageURL
        self.isLabelBacked = isLabelBacked
        self.assumptions = assumptions
        self.quantity = quantity
        self.unit = unit
        self.preparationState = preparationState
        self.brand = brand
        self.source = source
        self.confidence = confidence ?? source.defaultConfidence
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        calories = FlexibleJSONNumber.double(c, .calories)
        proteinG = FlexibleJSONNumber.double(c, .proteinG)
        carbsG = FlexibleJSONNumber.double(c, .carbsG)
        fatG = FlexibleJSONNumber.double(c, .fatG)
        fiberG = FlexibleJSONNumber.optionalDouble(c, .fiberG) ?? 0
        items = try c.decodeIfPresent([String].self, forKey: .items) ?? []
        lineItems = try c.decodeIfPresent([MealLineItem].self, forKey: .lineItems) ?? []
        barcode = nil
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        isLabelBacked = false
        assumptions = []
        quantity = FlexibleJSONNumber.optionalDouble(c, .quantity) ?? 1
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "serving"
        preparationState = try c.decodeIfPresent(String.self, forKey: .preparationState)
        brand = try c.decodeIfPresent(String.self, forKey: .brand)
        if let raw = try c.decodeIfPresent(String.self, forKey: .source),
           let parsed = MacroTrackingEngine.NutritionSource(rawValue: raw) {
            source = parsed
        } else {
            source = .genericEstimate
        }
        if let raw = try c.decodeIfPresent(String.self, forKey: .confidence),
           let parsed = MacroTrackingEngine.NutritionConfidence(rawValue: raw) {
            confidence = parsed
        } else {
            confidence = source.defaultConfidence
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(calories, forKey: .calories)
        try c.encode(proteinG, forKey: .proteinG)
        try c.encode(carbsG, forKey: .carbsG)
        try c.encode(fatG, forKey: .fatG)
        if fiberG > 0 { try c.encode(fiberG, forKey: .fiberG) }
        try c.encode(items, forKey: .items)
        try c.encode(lineItems, forKey: .lineItems)
        try c.encodeIfPresent(imageURL, forKey: .imageURL)
        try c.encode(quantity, forKey: .quantity)
        try c.encode(unit, forKey: .unit)
        try c.encodeIfPresent(preparationState, forKey: .preparationState)
        try c.encodeIfPresent(brand, forKey: .brand)
        try c.encode(source.rawValue, forKey: .source)
        try c.encode(confidence.rawValue, forKey: .confidence)
    }

    /// Each element becomes one row in Today's log.
    func entriesForLogging() -> [MealPayload] {
        let blankName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if blankName && lineItems.isEmpty && items.isEmpty { return [] }
        if !lineItems.isEmpty {
            let logged = lineItems.map { item in
                let clean = FoodItemNaming.sanitizedLineItem(item)
                let itemSource = item.source.flatMap(MacroTrackingEngine.NutritionSource.init) ?? source
                let itemConfidence = item.confidence.flatMap(MacroTrackingEngine.NutritionConfidence.init) ?? confidence
                return MealPayload(
                    name: clean.name,
                    calories: clean.calories,
                    proteinG: clean.proteinG,
                    carbsG: clean.carbsG,
                    fatG: clean.fatG,
                    fiberG: clean.fiberG,
                    barcode: barcode,
                    imageURL: imageURL,
                    isLabelBacked: isLabelBacked,
                    assumptions: assumptions,
                    quantity: item.quantity ?? quantity,
                    unit: item.unit ?? unit,
                    preparationState: item.preparationState ?? preparationState,
                    brand: item.brand ?? brand,
                    source: itemSource,
                    confidence: itemConfidence
                )
            }
            if visionTotalsAlreadyLogged(lineItems) { return logged }
            let extras = uncoveredItemLabels(among: items, logged: logged, lineItems: lineItems)
            if extras.isEmpty { return logged }
            return logged + estimateEachLabel(extras)
        }

        let labels = items
            .map { FoodItemNaming.canonicalName(for: $0) }
            .filter { !$0.isEmpty }
        if labels.count > 1 {
            return estimateEachLabel(labels)
        }

        let loggedName = FoodItemNaming.stripDashes(
            (barcode == nil && source != .userProvided) ? FoodItemNaming.canonicalName(for: name) : name
        )
        return [MealPayload(
            name: loggedName,
            calories: calories,
            proteinG: proteinG,
            carbsG: carbsG,
            fatG: fatG,
            fiberG: fiberG,
            barcode: barcode,
            imageURL: imageURL,
            isLabelBacked: isLabelBacked,
            assumptions: assumptions,
            quantity: quantity,
            unit: unit,
            preparationState: preparationState,
            brand: brand,
            source: source,
            confidence: confidence
        )]
    }

    /// A high-confidence vision row already holds the plate totals. Do not add a table estimate on top.
    private func visionTotalsAlreadyLogged(_ lineItems: [MealLineItem]) -> Bool {
        guard confidence == .high else { return false }
        let lineCalories = lineItems.reduce(0.0) { $0 + $1.calories }
        return lineCalories > 0 && abs(lineCalories - calories) < 1
    }

    /// Item labels already named inside a line item are covered, even after the line is shortened to one food.
    private func uncoveredItemLabels(
        among items: [String],
        logged: [MealPayload],
        lineItems: [MealLineItem]
    ) -> [String] {
        items.compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let label = FoodItemNaming.canonicalName(for: trimmed)
            guard !label.isEmpty else { return nil }
            let covered = lineItems.contains { item in
                MealPayload.label(trimmed, isCoveredByLineItemName: item.name)
                    || MealPayload.label(label, isCoveredByLineItemName: item.name)
            } || logged.contains { FoodItemNaming.refersToSameFood($0.name, label) }
            return covered ? nil : label
        }
    }

    private static func label(_ label: String, isCoveredByLineItemName name: String) -> Bool {
        if FoodItemNaming.refersToSameFood(name, label) { return true }
        let needle = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.count >= 3 else { return false }
        return name.lowercased().contains(needle)
    }

    /// Split combined labels by estimating each food — never invent equal-share macros.
    private func estimateEachLabel(_ labels: [String]) -> [MealPayload] {
        labels.flatMap { label in
            let entries = FoodAnalysisService.estimateOffline(from: label).entriesForLogging()
            if !entries.isEmpty { return entries }
            return [MealPayload(
                name: label,
                calories: calories,
                proteinG: proteinG,
                carbsG: carbsG,
                fatG: fatG,
                source: .genericEstimate,
                confidence: .low
            )]
        }
    }
}

enum MealLogging {
    static func insert(_ payload: MealPayload, into context: ModelContext) {
        _ = insertReturningMeals(payload, into: context)
    }

    @discardableResult
    static func insertReturningMeals(
        _ payload: MealPayload,
        into context: ModelContext,
        photoData: Data? = nil,
        analysisConfidence: Double? = nil,
        estimating: Bool = false
    ) -> [Meal] {
        let reconciled = payload.confidence == .high ? payload : FoodAnalysisService.reconcileMealPayload(payload)
        var inserted: [Meal] = []
        var shared: [(name: String, calories: Double, proteinG: Double, loggedAt: Date)] = []
        for entry in reconciled.entriesForLogging() {
            let name = entry.source == .userProvided ? FoodItemNaming.stripDashes(entry.name.trimmingCharacters(in: .whitespacesAndNewlines)) : FoodItemNaming.canonicalName(for: entry.name)
            let meal = Meal(
                name: name,
                calories: entry.calories,
                proteinG: entry.proteinG,
                carbsG: entry.carbsG,
                fatG: entry.fatG,
                photoData: photoData,
                items: reconciled.items,
                assumptions: reconciled.assumptions.isEmpty ? entry.assumptions : reconciled.assumptions,
                confidence: analysisConfidence,
                isEstimate: entry.confidence != .high,
                barcode: entry.barcode ?? reconciled.barcode,
                productImageURL: entry.imageURL ?? reconciled.imageURL,
                quantity: entry.quantity,
                unit: entry.unit,
                preparationState: entry.preparationState,
                brand: entry.brand,
                nutritionSource: entry.source.rawValue,
                nutritionConfidence: entry.confidence.rawValue
            )
            if estimating {
                var notes = meal.assumptions
                if !notes.contains(Meal.estimatingMarker) {
                    notes.append(Meal.estimatingMarker)
                }
                meal.assumptionsJSON = (try? JSONEncoder().encode(notes)).flatMap { String(data: $0, encoding: .utf8) }
                meal.isEstimate = true
            }
            context.insert(meal)
            inserted.append(meal)
            shared.append((name: name, calories: entry.calories, proteinG: entry.proteinG, loggedAt: meal.loggedAt))
        }
        try? context.save()

        shareToPack(shared)
        return inserted
    }

    /// Modify an existing row in place (quantity corrections). Do not insert a duplicate.
    static func update(_ meal: Meal, with payload: MealPayload, in context: ModelContext) {
        let reconciled = FoodAnalysisService.reconcileMealPayload(payload)
        let entry = reconciled.entriesForLogging().first ?? reconciled
        meal.apply(MealPayload(
            name: FoodItemNaming.canonicalName(for: entry.name),
            calories: entry.calories,
            proteinG: entry.proteinG,
            carbsG: entry.carbsG,
            fatG: entry.fatG,
            barcode: entry.barcode ?? meal.barcode,
            isLabelBacked: entry.isLabelBacked,
            assumptions: entry.assumptions,
            quantity: entry.quantity,
            unit: entry.unit,
            preparationState: entry.preparationState,
            brand: entry.brand,
            source: entry.source,
            confidence: entry.confidence
        ))
        try? context.save()
        shareToPack(meal: meal)
    }

    /// Writes resolved macros onto the rows already on Today. Does not delete a row if a lookup comes back short.
    static func refine(
        ids: [UUID],
        with payload: MealPayload,
        in context: ModelContext,
        keepLoggedNames: Bool = true
    ) {
        guard !ids.isEmpty else { return }
        let entries = payload.entriesForLogging()
        guard !entries.isEmpty else { return }
        let existing = (try? context.fetch(FetchDescriptor<Meal>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        let rows = ids.compactMap { byID[$0] }
        let count = min(rows.count, entries.count)
        for index in 0..<count {
            let entry = entries[index]
            // Existing entries may have been saved initially as regular soda.
            let spiritSoda = StapleNutritionDatabase.spiritSodaEntry(for: entry.name) != nil
                && entry.source == .genericEstimate
                && (entry.unit == "drink" || entry.unit == "drinks")
            // The lookup refines the numbers. The name and quantity the user logged stay,
            // so "2 Eggs" never turns into "1 Egg" behind their back.
            let loggedName = rows[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            let keepName = keepLoggedNames && !loggedName.isEmpty
            rows[index].apply(MealPayload(
                name: keepName ? loggedName : FoodItemNaming.canonicalName(for: entry.name),
                calories: entry.calories,
                proteinG: entry.proteinG,
                carbsG: entry.carbsG,
                fatG: entry.fatG,
                assumptions: entry.assumptions.filter { $0 != Meal.estimatingMarker },
                quantity: keepName && !spiritSoda ? (rows[index].quantity ?? entry.quantity) : entry.quantity,
                unit: keepName && !spiritSoda ? (rows[index].unit ?? entry.unit ?? "serving") : entry.unit,
                preparationState: entry.preparationState,
                brand: entry.brand,
                source: entry.source,
                confidence: entry.confidence
            ))
            if var notes = rows[index].assumptionsJSON,
               let data = notes.data(using: .utf8),
               var decoded = try? JSONDecoder().decode([String].self, from: data) {
                decoded.removeAll { $0 == Meal.estimatingMarker }
                notes = (try? JSONEncoder().encode(decoded)).flatMap { String(data: $0, encoding: .utf8) } ?? notes
                rows[index].assumptionsJSON = notes
            }
        }
        if entries.count > rows.count {
            let extra = Array(entries.dropFirst(rows.count))
            for entry in extra {
                _ = insertReturningMeals(entry, into: context)
            }
        }
        try? context.save()
    }

    /// Swap a just-logged estimate for a resolved meal without adding duplicate rows.
    @discardableResult
    static func replace(meals: [Meal], with payload: MealPayload, in context: ModelContext) -> [Meal] {
        guard !meals.isEmpty else { return [] }
        for meal in meals {
            context.delete(meal)
        }
        return insertReturningMeals(payload, into: context)
    }

    static func shareToPack(_ meals: [(name: String, calories: Double, proteinG: Double, loggedAt: Date)]) {
        Task {
            for item in meals {
                await PackService.shared.shareMeal(
                    name: item.name,
                    calories: item.calories,
                    proteinG: item.proteinG,
                    loggedAt: item.loggedAt
                )
            }
        }
    }

    static func shareToPack(meal: Meal) {
        shareToPack([(
            FoodItemNaming.displayTitle(for: meal.name),
            meal.calories,
            meal.proteinG,
            meal.loggedAt
        )])
    }
}

/// Photo and chat models sometimes send calories as strings ("150") or integers.
enum FlexibleJSONNumber {
    static func double<K: CodingKey>(
        _ container: KeyedDecodingContainer<K>,
        _ key: K,
        default defaultValue: Double = 0
    ) -> Double {
        optionalDouble(container, key) ?? defaultValue
    }

    static func optionalDouble<K: CodingKey>(
        _ container: KeyedDecodingContainer<K>,
        _ key: K
    ) -> Double? {
        if let value = try? container.decode(Double.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return Double(value)
        }
        if let text = try? container.decode(String.self, forKey: key) {
            let cleaned = text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: "")
            return Double(cleaned)
        }
        return nil
    }
}


/// Larry's log confirmation, rebuilt from the rows actually saved on Today,
/// so what he says matches the chip and the log.
enum SavedLogConfirmation {
    struct Row: Equatable {
        var name: String
        var calories: Double
        var proteinG: Double
        var carbsG: Double
        var fatG: Double
    }

    static func reply(for rows: [Row]) -> String? {
        let rows = rows.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !rows.isEmpty else { return nil }
        let names = rows.map { FoodItemNaming.displayTitle(for: $0.name) }
        let joined: String
        if names.count == 1 {
            joined = names[0]
        } else {
            joined = names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        }
        func n(_ v: Double) -> Int { Int(v.rounded()) }
        let cal = n(rows.reduce(0) { $0 + $1.calories })
        let p = n(rows.reduce(0) { $0 + $1.proteinG })
        let c = n(rows.reduce(0) { $0 + $1.carbsG })
        let f = n(rows.reduce(0) { $0 + $1.fatG })
        let proteinTotal = rows.reduce(0) { $0 + $1.proteinG }
        let calorieTotal = rows.reduce(0) { $0 + $1.calories }
        let junk = rows.contains { LarryJunkFood.goesStraightToTheThighs($0.name) }
        if !junk, LarryQuoteBank.isDecentProtein(calories: calorieTotal, protein: proteinTotal) {
            let facts = "Logged \(joined). \(cal) calories, \(p) grams protein, \(c) grams carbs, and \(f) grams fat."
            let line = LarryQuoteBank.grudgingProteinLine(for: joined)
            let full = FoodItemNaming.stripDashes(facts + " " + line)
            if full.split(whereSeparator: { $0.isWhitespace }).count <= 40 { return full }
            let compact = "Logged \(joined). \(cal) calories and \(p) grams protein."
            let fitting = LarryQuoteBank.grudgingProtein.filter {
                (compact + " " + $0).split(whereSeparator: { $0.isWhitespace }).count <= 40
            }
            if fitting.contains(line) { return FoodItemNaming.stripDashes(compact + " " + line) }
            if !fitting.isEmpty {
                let index = LarryQuoteBank.grudgingProtein.firstIndex(of: line) ?? 0
                return FoodItemNaming.stripDashes(compact + " " + fitting[index % fitting.count])
            }
            return FoodItemNaming.stripDashes(compact + " I'll give you that one. Grudgingly.")
        }
        let text = "Logged \(joined). \(cal) calories, \(p) grams protein, \(c) grams carbs, and \(f) grams fat. That's what's on the log."
        return FoodItemNaming.stripDashes(text)
    }

    /// A 0 calorie estimate for a phrase that names no food must never be inserted.
    static func isZeroCalorieNonFood(utterance: String, calories: Double, names: [String]) -> Bool {
        guard calories <= 0.5 else { return false }
        if FoodLogIntent.isHavingClauseWithoutFood(utterance) { return true }
        return !([utterance] + names).contains { namesAFood($0) }
    }

    private static func namesAFood(_ text: String) -> Bool {
        let lower = text.lowercased()
        if BrandedFoodResolver.namesABrand(lower) { return true }
        if StapleNutritionDatabase.match(in: lower) != nil { return true }
        let zeroCalorieFoods: Set<String> = ["water", "diet", "coffee", "tea", "sparkling"]
        let tokens = lower.split { !$0.isLetter }.map(String.init)
        if tokens.contains(where: { zeroCalorieFoods.contains($0) }) { return true }
        // Unknown names count as food elsewhere, so lean on the offline estimate:
        // a phrase that resolves to real calories names food.
        return FoodAnalysisService.estimateOffline(from: text).calories > 0.5
    }
}
