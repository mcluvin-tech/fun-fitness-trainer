import Foundation
import os

struct BarcodeNutritionDetails: Equatable, Sendable {
    enum Source: String, Sendable {
        case openFoodFacts = "Open Food Facts"
        case alternativeBarcode = "Open Food Facts, alternate barcode"
        case nameSearch = "Open Food Facts, matched by product name"
        case usda = "USDA FoodData Central"
        case estimate = "Larry's estimate"
        case label = "Nutrition Facts label"
        case manual = "Entered manually"
        case unknown = "Nutrition unavailable"
    }

    var source: Source = .openFoodFacts
    var missing: Set<String> = []
    var warnings: [String] = []
    var unknownServing = false
    var per100: MacroTotals?
    var amountUnit = "g"
    var suspicious = false
    var matchedBarcode: String?
    var servingAmount: Double?
    var labelImageURL: URL?

    var isMissing: Bool { missing.contains("Calories") }
    var isComplete: Bool { missing.isEmpty }
    var isEstimate: Bool {
        source == .estimate || source == .unknown || source == .nameSearch
    }
}

extension BarcodeProductResult {
    func replacing(
        name: String? = nil,
        servingDescription: String?? = nil,
        perServing: MacroTotals? = nil,
        details: BarcodeNutritionDetails? = nil,
        imageURL: URL? = nil
    ) -> BarcodeProductResult {
        var result = BarcodeProductResult(
            barcode: barcode,
            name: name ?? self.name,
            brand: brand,
            servingDescription: servingDescription ?? self.servingDescription,
            imageURL: self.imageURL ?? imageURL,
            perServing: perServing ?? self.perServing,
            servingQuantityMl: servingQuantityMl
        )
        result.details = details ?? self.details
        return result
    }

    var nutrition: BarcodeNutritionDetails { details ?? BarcodeNutritionDetails() }

    var nutritionSource: MacroTrackingEngine.NutritionSource {
        switch nutrition.source {
        case .openFoodFacts, .alternativeBarcode: return .manufacturer
        case .nameSearch: return .database
        case .usda: return .usda
        case .estimate, .unknown: return .genericEstimate
        case .label: return .userLabel
        case .manual: return .userProvided
        }
    }

    var sourceNote: String {
        if nutrition.source == .unknown {
            return "Nutrition is unknown. Snap the Nutrition Facts label or enter the values."
        }
        var note = "Data from \(nutrition.source.rawValue)."
        if nutrition.source == .estimate { note = "Estimated by Larry." }
        if nutrition.source == .manual { note = "Nutrition entered manually." }
        if let matched = nutrition.matchedBarcode, matched != barcode {
            note += " Matched barcode \(matched)."
        }
        return note + " Confirm before saving."
    }

    func payload(servings: Double = 1) -> MealPayload {
        let m = perServing.scaled(by: servings)
        var assumptions = servingDescription.map { ["Serving: \($0)"] } ?? []
        if details != nil && (nutrition.isEstimate || nutrition.source != .openFoodFacts) {
            assumptions.append(sourceNote)
        }
        assumptions += nutrition.warnings
        return MealPayload(
            name: name,
            calories: m.calories,
            proteinG: m.proteinG,
            carbsG: m.carbsG,
            fatG: m.fatG,
            barcode: barcode,
            imageURL: imageURL?.absoluteString,
            isLabelBacked: !nutrition.isEstimate,
            assumptions: assumptions,
            quantity: servings,
            unit: "serving",
            brand: brand,
            source: nutritionSource,
            confidence: nutrition.isEstimate || nutrition.suspicious || !nutrition.isComplete
                ? .low : nutritionSource.defaultConfidence
        )
    }
}

extension BarcodeNormalization {
    static func asciiDigits(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { $0 >= 48 && $0 <= 57 }
    }

    static func checkDigit(_ body: String) -> Int {
        let nums = body.compactMap { $0.wholeNumberValue }
        var sum = 0
        for (i, n) in nums.reversed().enumerated() {
            sum += n * (i % 2 == 0 ? 3 : 1)
        }
        return (10 - sum % 10) % 10
    }

    static func isValidGTIN(_ code: String) -> Bool {
        guard asciiDigits(code), [8, 12, 13, 14].contains(code.count),
              let last = code.last?.wholeNumberValue else { return false }
        return checkDigit(String(code.dropLast())) == last
    }

    /// UPC-E is a zero-suppressed UPC-A. Only number systems 0 and 1 are valid.
    static func expandUPCE(_ raw: String) -> String? {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard asciiDigits(code), (6...8).contains(code.count) else { return nil }
        if code.count == 8 { return expandUPCE8(code) }
        let chars = Array(code)
        if code.count == 6 {
            return makeUPCE(system: "0", data: chars, suppliedCheck: nil)
        }
        // Seven digits: number system followed by six data digits.
        return makeUPCE(system: chars[0], data: Array(chars[1...6]), suppliedCheck: nil)
    }

    private static func expandUPCE8(_ code: String) -> String? {
        let c = Array(code)
        return makeUPCE(system: c[0], data: Array(c[1...6]), suppliedCheck: c[7])
    }

    private static func makeUPCE(system: Character, data d: [Character], suppliedCheck: Character?) -> String? {
        guard system == "0" || system == "1", d.count == 6 else { return nil }
        func part(_ range: ClosedRange<Int>) -> String { String(d[range]) }
        let body: String
        switch d[5] {
        case "0", "1", "2":
            body = String(system) + part(0...1) + String(d[5]) + "0000" + part(2...4)
        case "3":
            body = String(system) + part(0...2) + "00000" + part(3...4)
        case "4":
            body = String(system) + part(0...3) + "00000" + String(d[4])
        default:
            body = String(system) + part(0...4) + "0000" + String(d[5])
        }
        let full = body + String(checkDigit(body))
        if let suppliedCheck, full.last != suppliedCheck { return nil }
        return full
    }

    /// All equivalent GTIN forms, original first.
    static func allVariants(for raw: String) -> [String] {
        var digits = raw.filter { $0.isASCII && $0.isNumber }
        // GS1 payloads can be longer than 14 digits; callers pass extracted GTINs.
        if digits.isEmpty { return [] }
        var out: [String] = []
        func add(_ s: String) {
            if !s.isEmpty && !out.contains(s) { out.append(s) }
        }
        func forms(_ s: String) {
            add(s)
            var core = s
            // Only remove GTIN padding, never turn an EAN-8 into a shorter code.
            while core.count > 8 && core.hasPrefix("0") {
                if [9, 10, 11].contains(core.count) { break }
                if core.count == 12 { break }
                core.removeFirst()
            }
            if core.count == 12 || core.count == 13 || core.count == 14 || core.count == 8 {
                add(core)
            }
            if core.count == 8 || core.count == 12 || core.count == 13 {
                if core.count == 12 { add("0" + core) }
                if core.count < 13 {
                    add(String(repeating: "0", count: 13 - core.count) + core)
                }
                if core.count < 14 {
                    add(String(repeating: "0", count: 14 - core.count) + core)
                }
            }
        }
        if digits.count == 6 || digits.count == 7 {
            if let expanded = expandUPCE(digits) { forms(expanded) }
            add(digits)
            return out
        }
        forms(digits)
        if digits.count == 8, let expanded = expandUPCE(digits) {
            forms(expanded)
        }
        return out
    }

    static func equivalent(_ a: String, _ b: String) -> Bool {
        normalizedBarcode(a) == normalizedBarcode(b)
            || OpenFoodFactsBarcode.sameProduct(a, b)
    }

    /// GS1 element strings, Digital Link URLs and plain retail digits only.
    static func extractedPayload(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        let compact = text.replacingOccurrences(of: " ", with: "")
        if asciiDigits(compact) {
            if compact.count <= 14 { return compact }
            if compact.hasPrefix("01"), compact.count > 16 {
                let gtin = String(compact.dropFirst(2).prefix(14))
                return isValidGTIN(gtin) ? gtin : nil
            }
            return nil
        }
        let patterns = [
            #"\(01\)\s*(\d{14})"#,
            #"https?://[^?#]*/01/(\d{8,14})(?:[/?#]|$)"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let r = Range(m.range(at: 1), in: text) {
                let code = String(text[r])
                return isValidGTIN(code) ? code : nil
            }
        }
        return nil
    }
}

enum BarcodeNutritionChecks {
    static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isZeroCalorieProduct(_ name: String) -> Bool {
        let n = name.lowercased()
        if matches(n, #"\b(protein bar|fitcrunch|fit crunch|trubar|iqbar|iq bar|cookie|chocolate bar)\b"#) {
            return false
        }
        return matches(n, #"\b(water|diet|zero|sugar.free|unsweetened|black coffee|tea|seltzer|sparkling|club soda|soda water|gum|stevia|sweetener)\b"#)
    }

    static func isAlcohol(_ name: String) -> Bool {
        matches(name, #"\b(beer|wine|vodka|whiskey|whisky|rum|gin|tequila|bourbon|cocktail|cider|alcohol|liquor|lager|ipa)\b"#)
    }

    static func isProteinBar(_ name: String) -> Bool {
        if matches(name, #"\b(powder|shake|drink|wafer|bites|cereal|yogurt|crisps|puff)\b"#) { return false }
        return matches(name, #"\b(protein[ -]?bars?|energy bars?|nutrition bars?|fit ?crunch|tru ?bar|iq ?bar|quest bar)\b"#)
    }

    static func isClearlyCaloric(_ name: String) -> Bool {
        if isZeroCalorieProduct(name) { return false }
        return matches(name, #"\b(bars?|fit ?crunch|tru ?bar|iq ?bar|cookies?|chocolate|chips|bread|pizza|cereal|yogurt|milk|nuts|peanut|butter|candy|cake|crackers|rice|pasta|cheese|oil|soda|juice|beer|wine|vodka)\b"#)
    }

    static func needsZeroConfirmation(name: String, calories: Double, protein: Double, carbs: Double, fat: Double) -> Bool {
        guard calories <= 0 else { return false }
        if protein + carbs + fat > 0.5 { return true }
        return !isZeroCalorieProduct(name)
    }

    /// Returns warnings for values on one basis. All supplied values use that same basis.
    static func warnings(
        name: String,
        values: [Double?],
        grams: Double?,
        fiber: Double = 0,
        polyols: Double = 0
    ) -> [String] {
        var out: [String] = []
        let numbers = values.compactMap { $0 }
        if numbers.contains(where: { !$0.isFinite || $0 < 0 }) {
            return ["The database has invalid nutrition values."]
        }
        guard let kcal = values[0] else { return out }

        if let p = values[1], let c = values[2], let f = values[3], !isAlcohol(name) {
            let upper = 4 * p + 4 * c + 9 * f
            let lower = max(0, upper - 4 * min(c, fiber + polyols))
            let tolerance = max(35, kcal * 0.30)
            if kcal > upper + tolerance || kcal < lower - tolerance {
                // US labels do not always report sugar alcohols separately.
                let unknownPolyolSlack = isProteinBar(name) ? min(c * 4, upper * 0.35) : 0
                if kcal > upper + tolerance || kcal < lower - tolerance - unknownPolyolSlack {
                    out.append("Calories don't match the protein, carbs and fat in this record.")
                }
            }
            if kcal == 0 && p + c + f > 0 && out.isEmpty {
                out.append("This record lists zero calories but has macros.")
            }
        }

        if kcal == 0 && isClearlyCaloric(name) && out.isEmpty {
            out.append("This product should have calories, but the database lists zero.")
        }

        if let grams, grams > 0 {
            let per100 = kcal * 100 / grams
            if per100 > 920 {
                out.append("Calories per 100 g are impossibly high. The serving may be doubled.")
            }
            if isProteinBar(name), kcal > 0, per100 < 280 {
                out.append("This looks too low for a protein bar. The database may have halved the serving.")
            } else if isProteinBar(name), per100 > 700, per100 <= 920 {
                out.append("This looks too high for a protein bar. The serving may be doubled.")
            }
            if matches(name, #"\b(chocolate bar|milk chocolate|dark chocolate|potato chips)\b"#),
               kcal > 0, per100 < 300 {
                out.append("This looks too low for this kind of food. Check the serving.")
            }
            if let p = values[1], let c = values[2], let f = values[3],
               (p + c + f) * 100 / grams > 115 {
                out.append("The macros add up to more than the weight of the food.")
            }
        }
        return out
    }
}

enum BarcodeNutritionParser {
    static func number(_ value: Any?) -> Double? {
        let n: Double?
        switch value {
        case let v as NSNumber:
            if CFGetTypeID(v) == CFBooleanGetTypeID() { return nil }
            n = v.doubleValue
        case let v as Double: n = v
        case let v as Int: n = Double(v)
        case let v as String:
            n = Double(v.trimmingCharacters(in: .whitespacesAndNewlines))
        default: n = nil
        }
        guard let n, n.isFinite else { return nil }
        return n
    }

    static func strings(_ value: Any?) -> String {
        if let s = value as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let a = value as? [String] {
            return a.map { item -> String in
                if let colon = item.firstIndex(of: ":") { return String(item[item.index(after: colon)...]) }
                return item
            }.joined(separator: ", ")
        }
        return ""
    }
}

extension OpenFoodFactsService {
    static func parseNutrition(_ product: [String: Any], barcode: String) -> BarcodeProductResult? {
        let n = product["nutriments"] as? [String: Any] ?? [:]
        let basis = ((product["nutrition_data_per"] as? String)
            ?? (n["nutrition_data_per"] as? String) ?? "").lowercased()
        let servingBasis = basis.contains("serving")
        let desc = (product["serving_size"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let described = positive(servingAmount(from: desc))
        let quantity = positive(BarcodeNutritionParser.number(product["serving_quantity"]))
        var amount: Double?
        if let described, let quantity {
            amount = (quantity <= 32 && described > quantity * 3) ? described : quantity
        } else {
            amount = described ?? quantity
        }

        let productName = BarcodeNutritionParser.strings(product["product_name"])
        let allBrands = BarcodeNutritionParser.strings(product["brands"])
        let brand = allBrands.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        let categories = BarcodeNutritionParser.strings(product["categories_tags"]).replacingOccurrences(of: "-", with: " ")
        let name = displayName(productName: productName, brand: brand)

        func first(_ keys: [String]) -> Double? {
            for key in keys {
                if let v = BarcodeNutritionParser.number(n[key]) { return v }
            }
            return nil
        }

        func servingValue(_ key: String) -> Double? {
            if let v = first([key + "_serving"]) { return v }
            if servingBasis { return first([key]) }
            return nil
        }

        func hundredValue(_ key: String) -> Double? {
            if let v = first([key + "_100g", key + "_100ml"]) { return v }
            if !servingBasis { return first([key]) }
            return nil
        }

        func energy(serving: Bool) -> Double? {
            func get(_ key: String) -> Double? { serving ? servingValue(key) : hundredValue(key) }
            let kcal = get("energy-kcal")
            var kj = get("energy-kj")
            if kj == nil, let e = get("energy") {
                let unit = (n["energy_unit"] as? String ?? "").lowercased()
                // OFF stores the normalized suffixed energy fields in kJ.
                let hasSuffix = serving
                    ? first(["energy_serving"]) != nil
                    : first(["energy_100g", "energy_100ml"]) != nil
                kj = (!hasSuffix && unit == "kcal") ? e * 4.184 : e
            }
            if let kcal, kcal != 0 { return kcal }
            if let kj, kj != 0 { return kj / 4.184 }
            return kcal ?? kj
        }

        let keys = ["proteins", "carbohydrates", "fat"]
        let hasDirectServing = keys.contains { servingValue($0) != nil } || energy(serving: true) != nil
        let hasHundred = keys.contains { hundredValue($0) != nil } || energy(serving: false) != nil
        let unknownServing = amount == nil && !hasDirectServing && hasHundred
        let factor = (amount ?? 100) / 100

        func value(_ key: String) -> Double? {
            let s = servingValue(key)
            let h = hundredValue(key).map { $0 * factor }
            if let s {
                // A zero serving value alongside a nonzero per-100 g value is usually an incomplete record.
                if s == 0, let h, h >= 1 { return h }
                return s
            }
            return h
        }

        var p = value("proteins")
        var c = value("carbohydrates")
        var fat = value("fat")
        var kcal = energy(serving: true)
        let hundredEnergy = energy(serving: false)
        let convertedServing = hundredEnergy.map { $0 * factor }
        if let current = kcal {
            if current == 0, let other = convertedServing, other >= 1 { kcal = other }
        } else {
            kcal = convertedServing
        }

        // Correct kJ accidentally entered in a kcal field, as the previous parser did.
        if let current = kcal, current > 0, let pp = p, let cc = c, let ff = fat {
            let useServing = energy(serving: true) != nil && energy(serving: true) == current
            var kj: Double?
            if useServing {
                kj = servingValue("energy-kj") ?? servingValue("energy")
            } else {
                kj = (hundredValue("energy-kj") ?? hundredValue("energy")).map { $0 * factor }
            }
            if !BarcodeNutritionChecks.isAlcohol(name) {
                kcal = MacroTrackingEngine.normalizedEnergy(
                    reportedCalories: current, kilojoules: kj,
                    proteinG: pp, carbsG: cc, fatG: ff
                )
            }
        }

        var details = BarcodeNutritionDetails()
        let checkName = name + " " + (isProteinBarCategory(categories) ? " protein bar" : "")

        // An all-zero record for a snack is not real nutrition.
        if let k = kcal, k == 0 {
            let macros = [p, c, fat]
            let allZeroOrMissing = macros.allSatisfy { ($0 ?? 0) == 0 }
            if allZeroOrMissing {
                let explicitlyZero = macros.allSatisfy { $0 == 0 }
                if BarcodeNutritionChecks.isClearlyCaloric(checkName)
                    || (!explicitlyZero && !BarcodeNutritionChecks.isZeroCalorieProduct(checkName)) {
                    kcal = nil
                    p = nil; c = nil; fat = nil
                }
            }
        }

        let values = [kcal, p, c, fat]
        for (i, label) in ["Calories", "Protein", "Carbs", "Fat"].enumerated() {
            if values[i] == nil || (values[i] ?? 0) < 0 || !(values[i] ?? 0).isFinite {
                details.missing.insert(label)
            }
        }

        func clean(_ v: Double?) -> Double {
            guard let v, v.isFinite, v >= 0 else { return 0 }
            return v
        }
        let totals = MacroTotals(calories: clean(kcal), proteinG: clean(p), carbsG: clean(c), fatG: clean(fat))

        // If serving energy exists but serving weight is unknown, category checks use per-100 g data.
        let fiber = value("fiber") ?? 0
        let polyols = (value("polyols") ?? 0) + (value("sugar-alcohol") ?? 0)
        details.warnings = BarcodeNutritionChecks.warnings(
            name: checkName, values: values, grams: amount ?? (unknownServing ? 100 : nil),
            fiber: max(0, fiber), polyols: max(0, polyols)
        )
        if amount == nil, let h = hundredEnergy, !unknownServing {
            let extra = BarcodeNutritionChecks.warnings(
                name: checkName,
                values: [h, hundredValue("proteins"), hundredValue("carbohydrates"), hundredValue("fat")],
                grams: 100,
                fiber: hundredValue("fiber") ?? 0,
                polyols: hundredValue("polyols") ?? 0
            )
            for w in extra where !details.warnings.contains(w) { details.warnings.append(w) }
        }
        if amount != nil, let s = energy(serving: true), let h = convertedServing,
           s > 20, h > 20 {
            let ratio = s / h
            if (ratio > 1.8 && ratio < 2.2) || (ratio > 0.45 && ratio < 0.56) {
                details.warnings.append("The serving and per-100 g calories disagree. One may be halved or doubled.")
            }
        }
        details.suspicious = !details.warnings.isEmpty
        details.unknownServing = unknownServing
        details.servingAmount = amount

        let servingMl = inferServingMl(
            servingDescription: desc,
            servingQuantity: amount ?? 100,
            nutriments: n
        )
        let liquid = servingMl != nil || basis.contains("100ml")
        details.amountUnit = liquid ? "ml" : "g"
        if let amount, amount > 0 {
            details.per100 = totals.scaled(by: 100 / amount)
        } else if unknownServing {
            details.per100 = totals
        }

        var result = BarcodeProductResult(
            barcode: barcode,
            name: name,
            brand: brand,
            servingDescription: unknownServing ? "100 \(details.amountUnit)" : desc,
            imageURL: productImageURL(from: product),
            perServing: totals,
            servingQuantityMl: servingMl
        )
        if amount != nil, (desc == nil || desc?.isEmpty == true), let amount {
            result = result.replacing(servingDescription: .some("\(BarcodeNutritionParser.format(amount)) \(details.amountUnit)"))
        }
        if !details.isComplete || details.suspicious {
            details.labelImageURL = BarcodeNutritionResolver.labelURL(product)
        }
        result.details = details
        return result
    }

    private static func positive(_ v: Double?) -> Double? {
        guard let v, v.isFinite, v > 0 else { return nil }
        return v
    }

    private static func isProteinBarCategory(_ categories: String) -> Bool {
        categories.lowercased().contains("protein bars")
    }
}

extension BarcodeNutritionParser {
    static func format(_ value: Double) -> String {
        if value == value.rounded() && abs(value) < 1_000_000 { return String(Int(value)) }
        return String(format: "%.1f", value)
    }
}

enum BarcodeTimeout {
    private final class Gate<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Error>?
        private var finished = false
        private var result: Result<T, Error>?

        func install(_ c: CheckedContinuation<T, Error>) {
            lock.lock()
            if finished, let result {
                lock.unlock()
                c.resume(with: result)
            } else {
                continuation = c
                lock.unlock()
            }
        }

        func finish(_ r: Result<T, Error>) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            result = r
            let c = continuation
            continuation = nil
            lock.unlock()
            c?.resume(with: r)
        }
    }

    /// Returns even if an underlying operation is slow to respond to cancellation.
    static func run<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let gate = Gate<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, Error>) in
                gate.install(c)
                let work = Task {
                    do { gate.finish(.success(try await operation())) }
                    catch { gate.finish(.failure(error)) }
                }
                Task {
                    try? await Task.sleep(nanoseconds: UInt64(max(0.001, seconds) * 1_000_000_000))
                    gate.finish(.failure(URLError(.timedOut)))
                    work.cancel()
                }
            }
        } onCancel: {
            gate.finish(.failure(CancellationError()))
        }
    }
}


struct BarcodeNutritionResolver: Sendable {
    var product: @Sendable (String, TimeInterval) async throws -> BarcodeProductResult?
    var search: @Sendable (String) async throws -> [BarcodeProductResult]
    var estimate: @Sendable (String) async -> MealPayload?
    var usda: @Sendable (String) async -> BarcodeProductResult? = { _ in nil }
    var timeout: TimeInterval = 8

    static let logger = Logger(subsystem: "com.lukeeidsvold.funfitnesstrainer", category: "BarcodeNutrition")

    static func usable(_ p: BarcodeProductResult) -> Bool {
        !p.nutrition.isMissing && !p.nutrition.suspicious && p.nutrition.isComplete
    }

    func resolve(barcode raw: String) async throws -> BarcodeProductResult {
        let variants = BarcodeNormalization.allVariants(for: raw)
        guard !variants.isEmpty else { throw APIError.serverMessage("Enter a valid barcode.") }
        let normalized = BarcodeNormalization.normalizedBarcode(raw)
        let code = (normalized.count == 6 || normalized.count == 7) ? variants[0] : normalized

        var found: [BarcodeProductResult] = []
        var networkFailed = false

        func log(_ message: String) {
            Self.logger.notice("Barcode \(code, privacy: .public): \(message, privacy: .public)")
        }

        func fetch(_ variant: String, seconds: TimeInterval) async throws -> BarcodeProductResult? {
            let product = self.product
            return try await BarcodeTimeout.run(seconds: seconds) {
                try await product(variant, seconds)
            }
        }

        do {
            if let p = try await fetch(variants[0], seconds: timeout) {
                if Self.usable(p) && !variants[0].isEmpty {
                    // Keep the scanned barcode visible even when the first candidate expanded a short code.
                    var d = p.nutrition
                    if p.barcode != code { d.matchedBarcode = p.barcode }
                    var result = BarcodeProductResult(
                        barcode: code, name: p.name, brand: p.brand,
                        servingDescription: p.servingDescription, imageURL: p.imageURL,
                        perServing: p.perServing, servingQuantityMl: p.servingQuantityMl
                    )
                    result.details = d
                    return result
                }
                found.append(p)
                log(p.nutrition.isMissing ? "nutrition missing" :
                    p.nutrition.suspicious ? "nutrition failed sanity check: " + p.nutrition.warnings.joined(separator: " ") :
                    "some nutrition fields missing")
            } else {
                log("product not found")
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            networkFailed = true
            log("lookup failed: \(error.localizedDescription)")
        }
        try Task.checkCancellation()

        func combined(
            _ p: BarcodeProductResult,
            source: BarcodeNutritionDetails.Source,
            warnings extra: [String] = []
        ) -> BarcodeProductResult {
            let first = found.first(where: { $0.name != "Packaged food" }) ?? found.first
            var d = p.nutrition
            d.source = source
            if source == .alternativeBarcode || source == .nameSearch || source == .usda {
                if !BarcodeNormalization.equivalent(p.barcode, code) {
                    d.matchedBarcode = p.barcode
                }
            }
            var notes: [String] = []
            if let first {
                if first.nutrition.suspicious {
                    notes += first.nutrition.warnings.map { "Original database record: " + $0 }
                } else if !first.nutrition.isComplete {
                    notes.append("The first database record was missing nutrition. Larry pulled these values from another source.")
                }
            } else if networkFailed {
                notes.append("The food database didn't respond. Check these values before saving.")
            }
            for n in d.warnings + extra where !notes.contains(n) { notes.append(n) }
            d.warnings = notes
            if d.labelImageURL == nil && d.isEstimate {
                d.labelImageURL = first?.nutrition.labelImageURL
            }
            let useOriginal = source == .nameSearch || source == .estimate
            var result = BarcodeProductResult(
                barcode: code,
                name: useOriginal ? (first?.name ?? p.name) : p.name,
                brand: first?.brand ?? p.brand,
                servingDescription: p.servingDescription,
                imageURL: first?.imageURL ?? p.imageURL,
                perServing: p.perServing,
                servingQuantityMl: p.servingQuantityMl
            )
            result.details = d
            return result
        }

        // Equivalent codes in parallel, with a single overall deadline.
        let alternatives = Array(variants.dropFirst())
        let productLookup = self.product
        let alternateSeconds = networkFailed ? min(timeout, 3) : min(timeout, 5)
        if !alternatives.isEmpty && !(networkFailed && found.isEmpty && timeout <= 0) {
            let results: [BarcodeProductResult] = await withTaskGroup(of: (Int, BarcodeProductResult?, Bool).self) { group in
                for (index, variant) in alternatives.enumerated() {
                    group.addTask {
                        do {
                            let p = try await BarcodeTimeout.run(seconds: alternateSeconds) {
                                try await productLookup(variant, alternateSeconds)
                            }
                            return (index, p, false)
                        } catch {
                            return (index, nil, true)
                        }
                    }
                }
                var collected: [(Int, BarcodeProductResult)] = []
                for await (index, p, _) in group {
                    if let p { collected.append((index, p)) }
                }
                return collected.sorted { $0.0 < $1.0 }.map { $0.1 }
            }
            try Task.checkCancellation()
            if let good = results.first(where: Self.usable) {
                log("using alternate barcode \(good.barcode)")
                return combined(good, source: .alternativeBarcode)
            }
            found += results
        }

        // USDA knows some barcodes that Open Food Facts does not.
        let usdaLookup = self.usda
        let usdaCode = BarcodeNormalization.expandUPCE(code) ?? code
        if let usdaProduct = try? await BarcodeTimeout.run(seconds: min(timeout, 4), operation: {
            await usdaLookup(usdaCode)
        }) {
            var candidate = usdaProduct
            var d = candidate.nutrition
            if candidate.details == nil {
                d.source = .usda
                d.warnings = BarcodeNutritionChecks.warnings(
                    name: candidate.name,
                    values: [candidate.perServing.calories, candidate.perServing.proteinG,
                             candidate.perServing.carbsG, candidate.perServing.fatG],
                    grams: nil
                )
                d.suspicious = !d.warnings.isEmpty
                candidate.details = d
            }
            if Self.usable(candidate) {
                log("using USDA")
                return combined(candidate, source: .usda)
            }
        }
        try Task.checkCancellation()

        let identified = found.first(where: { $0.name != "Packaged food" && !$0.name.isEmpty }) ?? found.first
        let query: String? = identified.flatMap { p in
            p.name == "Packaged food" ? nil : Self.searchQuery(name: p.name, brand: p.brand)
        }

        if let identified, let query {
            let searchLookup = self.search
            do {
                let matches = try await BarcodeTimeout.run(seconds: min(max(timeout, 1), 8)) {
                    try await searchLookup(query)
                }
                let ranked = matches
                    .filter { Self.usable($0) }
                    .compactMap { p -> (BarcodeProductResult, Double)? in
                        guard let score = Self.matchScore(original: identified, candidate: p) else { return nil }
                        return (p, score)
                    }
                    .sorted { $0.1 > $1.1 }
                if let best = ranked.first?.0 {
                    log("using Open Food Facts name match \(best.barcode)")
                    return combined(best, source: .nameSearch)
                }
                log("name search had no reliable match")
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                log("name search failed: \(error.localizedDescription)")
            }
            try Task.checkCancellation()

            let estimator = self.estimate
            var utterance = "One serving of \(query)."
            if let serving = identified.servingDescription, !serving.isEmpty, !identified.nutrition.unknownServing {
                utterance += " The serving is \(serving)."
            }
            let requestText = utterance
            var estimated: MealPayload?
            do {
                estimated = try await BarcodeTimeout.run(seconds: max(timeout, min(16, timeout * 2))) {
                    await estimator(requestText)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                log("estimate failed: \(error.localizedDescription)")
            }
            try Task.checkCancellation()

            if let e = estimated {
                let values = [e.calories, e.proteinG, e.carbsG, e.fatG]
                let valid = values.allSatisfy { $0.isFinite && $0 >= 0 }
                let nonzero = e.calories > 0 || BarcodeNutritionChecks.isZeroCalorieProduct(identified.name)
                let warnings = BarcodeNutritionChecks.warnings(
                    name: identified.name,
                    values: values.map { Optional($0) },
                    grams: identified.nutrition.servingAmount
                )
                if valid && nonzero && warnings.isEmpty {
                    var d = BarcodeNutritionDetails()
                    d.source = .estimate
                    d.warnings = ["Larry estimated this from the product name. Snap the Nutrition Facts label for exact numbers."]
                    var p = BarcodeProductResult(
                        barcode: code,
                        name: identified.name,
                        brand: identified.brand,
                        servingDescription: identified.nutrition.unknownServing ? "1 serving" : (identified.servingDescription ?? "1 serving"),
                        imageURL: identified.imageURL,
                        perServing: MacroTotals(calories: e.calories, proteinG: e.proteinG, carbsG: e.carbsG, fatG: e.fatG),
                        servingQuantityMl: identified.servingQuantityMl
                    )
                    p.details = d
                    log("using server estimate")
                    return combined(p, source: .estimate)
                }
                log("server estimate missing or implausible")
            }
        }
        try Task.checkCancellation()

        // Never return a suspicious or missing record as though it were confirmed nutrition.
        // Keep a partial, otherwise plausible record visible, marking missing fields unknown.
        if let partial = found.first(where: { !$0.nutrition.suspicious && !$0.nutrition.isMissing }),
           partial.perServing != MacroTotals() {
            var d = partial.nutrition
            d.warnings.append("Some nutrition values are missing. Snap the Nutrition Facts label or enter them.")
            var p = BarcodeProductResult(
                barcode: code, name: partial.name, brand: partial.brand,
                servingDescription: partial.servingDescription, imageURL: partial.imageURL,
                perServing: partial.perServing, servingQuantityMl: partial.servingQuantityMl
            )
            p.details = d
            return p
        }

        var d = BarcodeNutritionDetails()
        d.source = .unknown
        d.missing = ["Calories", "Protein", "Carbs", "Fat"]
        if let bad = found.first(where: { $0.nutrition.suspicious }) {
            d.warnings = bad.nutrition.warnings
            d.suspicious = true
        } else if networkFailed {
            d.warnings = ["Barcode \(code) was read. The food database didn't respond."]
        } else if found.isEmpty {
            d.warnings = ["Barcode \(code) was read, but that product isn't in the database."]
        } else {
            d.warnings = ["The food database has no nutrition for this product."]
        }
        d.labelImageURL = identified?.nutrition.labelImageURL
        log(d.warnings.joined(separator: " "))
        var result = BarcodeProductResult(
            barcode: code,
            name: identified?.name ?? "Packaged food",
            brand: identified?.brand,
            servingDescription: nil,
            imageURL: identified?.imageURL,
            perServing: MacroTotals(),
            servingQuantityMl: nil
        )
        result.details = d
        return result
    }

    static func searchQuery(name: String, brand: String?) -> String {
        var text = name
        if let brand, !brand.isEmpty,
           name.range(of: brand, options: [.caseInsensitive, .diacriticInsensitive]) == nil {
            text = brand + " " + name
        }
        return text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static let generic: Set<String> = [
        "the", "and", "with", "of", "a", "an", "high", "protein", "baked", "bar", "bars",
        "snack", "original", "energy", "nutrition", "product", "food", "robert", "irvine",
        "irvines", "chef", "xx", "brand"
    ]

    static func tokens(_ text: String) -> Set<String> {
        var t = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .lowercased()
        for (a, b) in [("fit crunch", "fitcrunch"), ("tru bar", "trubar"), ("iq bar", "iqbar"), ("'", ""), ("’", "")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return Set(t.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 2 })
    }

    static func matchScore(original: BarcodeProductResult, candidate: BarcodeProductResult) -> Double? {
        if OpenFoodFactsBarcode.sameProduct(original.barcode, candidate.barcode) { return 2 }
        let a = tokens(searchQuery(name: original.name, brand: original.brand))
        let b = tokens(searchQuery(name: candidate.name, brand: candidate.brand))
        guard !a.isEmpty, !b.isEmpty else { return nil }

        // Require the same brand when one is known.
        if let brand = original.brand, !brand.isEmpty {
            let bt = tokens(brand).subtracting(generic)
            let compactBrand = brand.lowercased().filter { $0.isLetter || $0.isNumber }
            let candidateText = (candidate.name + " " + (candidate.brand ?? "")).lowercased().filter { $0.isLetter || $0.isNumber }
            if !bt.isEmpty && bt.isDisjoint(with: b) && !candidateText.contains(compactBrand) {
                return nil
            }
        }

        let brandTokens = tokens(original.brand ?? "").union(tokens(candidate.brand ?? ""))
        var af = a.subtracting(generic).subtracting(brandTokens)
        var bf = b.subtracting(generic).subtracting(brandTokens)
        if af.isEmpty { af = a.subtracting(generic) }
        if bf.isEmpty { bf = b.subtracting(generic) }
        guard !af.isEmpty, !bf.isEmpty else { return a == b ? 0.8 : nil }

        let intersection = af.intersection(bf)
        let recall = Double(intersection.count) / Double(af.count)
        let precision = Double(intersection.count) / Double(bf.count)
        // Avoid swapping flavors, such as chocolate vs peanut butter, or a wafer for a baked bar.
        guard recall >= 0.75, precision >= 0.5 else { return nil }
        var score = recall * 0.7 + precision * 0.3
        if let x = original.nutrition.servingAmount, let y = candidate.nutrition.servingAmount,
           abs(x - y) <= max(2, x * 0.1) {
            score += 0.15
        }
        if candidate.nutrition.unknownServing { score -= 0.1 }
        return score
    }
}

extension BarcodeNutritionResolver {
    static func live(timeout: TimeInterval = 8) -> BarcodeNutritionResolver {
        BarcodeNutritionResolver(
            product: { code, seconds in
                try await OpenFoodFactsService.fetchNutritionProduct(code: code, timeout: seconds)
            },
            search: { query in
                try await OpenFoodFactsService.searchNutritionProducts(query: query)
            },
            estimate: { text in
                // Call directly so a bad database record cannot be fed back as a brand hint.
                if let test = MealEstimator.estimateForTests { return await test(text) }
                guard MealEstimator.allowNetworkEstimate else { return nil }
                do {
                    let data = try await SupabaseService.shared.invokeFunction(
                        name: "estimate-meal",
                        body: ["utterance": text, "model": MealEstimateConfig.modelID],
                        timeout: MealEstimateConfig.timeout,
                        retries: 0
                    )
                    return MealEstimator.parseBarcodeEstimate(data)
                } catch {
                    logger.notice("Barcode estimate failed: \(error.localizedDescription, privacy: .public)")
                    return nil
                }
            },
            usda: { code in
                let env = ProcessInfo.processInfo.environment
                if env["XCTestConfigurationFilePath"] != nil { return nil }
                return try? await USDAFoodDataService.lookup(barcode: code)
            },
            timeout: timeout
        )
    }
}

extension MealEstimator {
    static func parseBarcodeEstimate(_ data: Data) -> MealPayload? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["error"] == nil,
              let items = json["items"] as? [[String: Any]], !items.isEmpty else { return nil }
        for key in ["calories", "protein_g", "carbs_g", "fat_g"] {
            guard BarcodeNutritionParser.number(json[key]) != nil else { return nil }
        }
        return meal(from: data)
    }
}

extension OpenFoodFactsService {
    static let nutritionFields = "code,product_name,product_name_en,brands,nutriments,serving_size,serving_quantity,serving_quantity_unit,nutrition_data_per,categories_tags,quantity,image_nutrition_url,image_front_small_url,image_front_url,image_small_url,image_url"

    private static func nutritionData(_ url: URL, timeout: TimeInterval, allow404: Bool = false) async throws -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue("FunFitnessTrainer/1.0 (iOS; macro tracker)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if allow404 && http.statusCode == 404 { return nil }
        guard (200...299).contains(http.statusCode) else { throw APIError.httpError(http.statusCode) }
        return data
    }

    static func fetchNutritionProduct(code: String, timeout: TimeInterval) async throws -> BarcodeProductResult? {
        var components = URLComponents(string: "\(productURL)/\(code)")!
        components.queryItems = [URLQueryItem(name: "fields", value: nutritionFields)]
        guard let url = components.url else { throw APIError.invalidResponse }
        guard let data = try await nutritionData(url, timeout: timeout, allow404: true) else { return nil }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.invalidResponse
        }
        guard (json["status"] as? Int) == 1, var product = json["product"] as? [String: Any] else { return nil }
        if BarcodeNutritionParser.strings(product["product_name"]).isEmpty,
           let english = product["product_name_en"] as? String {
            product["product_name"] = english
        }
        return parseProduct(product, barcode: code)
    }

    static func searchNutritionProducts(query: String) async throws -> [BarcodeProductResult] {
        // Search-a-licious is the current Open Food Facts search service.
        var modern = URLComponents(string: "https://search.openfoodfacts.org/search")!
        modern.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "page_size", value: "20"),
            URLQueryItem(name: "fields", value: nutritionFields)
        ]
        var products: [[String: Any]] = []
        var firstError: Error?
        if let url = modern.url {
            do {
                if let data = try await nutritionData(url, timeout: 3.5),
                   let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let hits = json["hits"] as? [[String: Any]] {
                    products = hits
                } else {
                    throw APIError.invalidResponse
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                firstError = error
            }
        }
        let parsed = products.compactMap { product -> BarcodeProductResult? in
            guard let code = product["code"] as? String, !code.isEmpty else { return nil }
            return parseProduct(product, barcode: code)
        }
        if parsed.contains(where: BarcodeNutritionResolver.usable) { return parsed }

        try Task.checkCancellation()
        var legacy = URLComponents(string: searchURL)!
        legacy.queryItems = [
            URLQueryItem(name: "search_terms", value: query),
            URLQueryItem(name: "search_simple", value: "1"),
            URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: "20"),
            URLQueryItem(name: "fields", value: nutritionFields)
        ]
        guard let url = legacy.url else { throw APIError.invalidResponse }
        do {
            guard let data = try await nutritionData(url, timeout: 3),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let old = json["products"] as? [[String: Any]] else { throw APIError.invalidResponse }
            return parsed + old.compactMap { product in
                guard let code = product["code"] as? String, !code.isEmpty else { return nil }
                return parseProduct(product, barcode: code)
            }
        } catch {
            if !parsed.isEmpty { return parsed }
            throw firstError ?? error
        }
    }
}

/// Shared confirmation for both live cameras.
/// Short EAN-8 codes and OCR digits can have a valid checksum and still be wrong,
/// so they must repeat and give a longer retail barcode time to appear.
final class BarcodeScanGate: @unchecked Sendable {
    private let lock = NSLock()
    private struct Track {
        var code: String
        var count: Int
        var first: TimeInterval
        var last: TimeInterval
    }
    private var tracks: [String: Track] = [:]
    private var pending: String?
    private var locked = false
    private var generation = 0
    static let shortGrace: TimeInterval = 0.8

    func reset() {
        lock.lock(); defer { lock.unlock() }
        tracks = [:]
        pending = nil
        locked = false
        generation += 1
    }

    func currentGeneration() -> Int {
        lock.lock(); defer { lock.unlock() }
        return generation
    }

    enum Decision: Equatable {
        case ignore
        case wait
        case accept(String)
        case delayed(String, TimeInterval)
    }

    func observe(_ raw: String?, channel: String = "metadata", ocr: Bool = false,
                 now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Decision {
        lock.lock(); defer { lock.unlock() }
        guard !locked else { return .ignore }
        guard let raw else {
            tracks[channel] = nil
            return .ignore
        }
        let code = BarcodeNormalization.normalizedBarcode(raw)
        let valid = BarcodeNormalization.isValidGTIN(code)
            || ((code.count == 6 || code.count == 7) && BarcodeNormalization.expandUPCE(code) != nil)
        guard valid else {
            tracks[channel] = nil
            return .ignore
        }

        var track: Track
        if let old = tracks[channel], old.code == code,
           now - old.last <= (ocr ? 4.0 : 1.5) {
            track = old
            track.count += 1
            track.last = now
        } else {
            track = Track(code: code, count: 1, first: now, last: now)
        }

        let otherMatch = tracks.contains { key, value in
            key != channel && value.code == code && now - value.last <= 1.5
        }
        tracks[channel] = track

        let short = code.count <= 8
        if !short && (!ocr || track.count >= 2 || otherMatch) {
            locked = true
            pending = nil
            return .accept(code)
        }
        guard short, track.count >= 2 || otherMatch else { return .wait }

        pending = code
        let remaining = Self.shortGrace - (now - track.first)
        if remaining <= 0 {
            locked = true
            pending = nil
            return .accept(code)
        }
        return .delayed(code, remaining)
    }

    func finishDelayed(_ code: String, generation expected: Int) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard !locked, generation == expected, pending == code else { return nil }
        locked = true
        pending = nil
        return code
    }

    func submit(_ code: String?, channel: String, ocr: Bool = false,
                accept: @escaping (String) -> Void) {
        let gen = currentGeneration()
        switch observe(code, channel: channel, ocr: ocr) {
        case .accept(let value):
            accept(value)
        case .delayed(let value, let delay):
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [weak self] in
                if let confirmed = self?.finishDelayed(value, generation: gen) {
                    accept(confirmed)
                }
            }
        case .ignore, .wait:
            break
        }
    }
}

import UIKit

enum BarcodeLabelReader {
    /// Local OCR fills unread macros with zero. Detect which values were actually read.
    static func missingFields(lines: [String], label: FoodAnalysisResult) -> Set<String> {
        let text = lines.joined(separator: "\n").lowercased()
        var missing = Set<String>()
        let checks: [(String, Double, String)] = [
            ("Protein", label.proteinG, #"pr[eo]tein\s*[:\.]?\s*(?:<\s*)?\d"#),
            ("Carbs", label.carbsG, #"(?:carbohydrates?|total carbs?|carb)\.?\s*[:\.]?\s*(?:<\s*)?\d"#),
            ("Fat", label.fatG, #"total\s*fat\s*[:\.]?\s*(?:<\s*)?\d"#)
        ]
        for (name, value, pattern) in checks {
            if value == 0 && !BarcodeNutritionChecks.matches(text, pattern) {
                missing.insert(name)
            }
        }
        return missing
    }

    static func read(_ image: UIImage, product: BarcodeProductResult) async throws -> BarcodeProductResult {
        let lines = await FoodPhotoLocalAnalysis.recognizedLines(from: image)
        let local = FoodPhotoLocalAnalysis.parseNutritionFacts(from: lines)
        let serving = servingDescription(in: lines)

        if let local, missingFields(lines: lines, label: local).isEmpty,
           !(local.calories == 0 && BarcodeNutritionChecks.isClearlyCaloric(product.name)) {
            return apply(local, to: product, missing: [], serving: serving)
        }
        try Task.checkCancellation()

        if AppConfig.hasBackend,
           let jpeg = image.jpegDataForFoodAnalysis(maxBytes: 420_000, maxEdge: 1600) {
            do {
                var body: [String: Any] = [
                    "image_base64": "data:image/jpeg;base64," + jpeg.base64EncodedString(),
                    "user_hint": "Read the Nutrition Facts label for \(product.name). Use one printed serving."
                ]
                if !lines.isEmpty { body["ocr_text"] = lines.prefix(80).joined(separator: "\n") }
                let data = try await SupabaseService.shared.invokeFunction(
                    name: "analyze-food", body: body, timeout: 18, retries: 0
                )
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   json["label_detected"] as? Bool == true {
                    let decoded = try JSONDecoder().decode(FoodAnalysisResult.self, from: data)
                    var missing = Set<String>()
                    for (key, labelName) in [("calories","Calories"),("protein_g","Protein"),("carbs_g","Carbs"),("fat_g","Fat")] {
                        if let n = BarcodeNutritionParser.number(json[key]), n >= 0 { continue }
                        missing.insert(labelName)
                    }
                    let values = [decoded.calories, decoded.proteinG, decoded.carbsG, decoded.fatG]
                    if !missing.contains("Calories"), values.allSatisfy({ $0.isFinite && $0 >= 0 }) {
                        return apply(decoded, to: product, missing: missing, serving: serving)
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                BarcodeNutritionResolver.logger.notice("Label photo failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        if let local {
            let missing = missingFields(lines: lines, label: local)
            if !(local.calories == 0 && BarcodeNutritionChecks.isClearlyCaloric(product.name)) {
                return apply(local, to: product, missing: missing, serving: serving)
            }
        }
        throw APIError.serverMessage("Couldn't read the Nutrition Facts label. Try a clearer photo or enter the values.")
    }

    static func apply(_ label: FoodAnalysisResult, to product: BarcodeProductResult,
                      missing: Set<String>, serving: String?) -> BarcodeProductResult {
        var d = BarcodeNutritionDetails()
        d.source = .label
        d.missing = missing
        if !missing.isEmpty {
            d.warnings = ["Some label values couldn't be read. Enter them before saving."]
        }
        var result = BarcodeProductResult(
            barcode: product.barcode,
            name: product.name,
            brand: product.brand,
            servingDescription: serving ?? "1 serving",
            imageURL: product.imageURL,
            perServing: MacroTotals(calories: label.calories, proteinG: label.proteinG,
                                    carbsG: label.carbsG, fatG: label.fatG),
            servingQuantityMl: nil
        )
        result.details = d
        return result
    }

    private static func servingDescription(in lines: [String]) -> String? {
        let text = lines.joined(separator: " ")
        let pattern = #"serving\s*size\s*[:\.]?\s*((?:[^\n]{0,30}?)\(?\d+(?:\.\d+)?\s*(?:g|ml)\b\)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension BarcodeNutritionResolver {
    /// Search and estimate from a name the user entered when the barcode itself is unknown.
    static func byName(_ name: String) -> BarcodeNutritionResolver {
        var resolver = live()
        resolver.product = { code, _ in
            var d = BarcodeNutritionDetails()
            d.missing = ["Calories", "Protein", "Carbs", "Fat"]
            var p = BarcodeProductResult(
                barcode: code, name: name, brand: nil, servingDescription: nil,
                imageURL: nil, perServing: MacroTotals(), servingQuantityMl: nil
            )
            p.details = d
            return p
        }
        resolver.usda = { _ in nil }
        // Fetch nutrition photos only for the initial scan, not for a user-entered name.
        let originalSearch = resolver.search
        resolver.search = { query in try await originalSearch(query) }
        return resolver
    }

    static func labelURL(_ product: [String: Any]) -> URL? {
        guard let raw = product["image_nutrition_url"] as? String else { return nil }
        return URL(string: raw)
    }
}
