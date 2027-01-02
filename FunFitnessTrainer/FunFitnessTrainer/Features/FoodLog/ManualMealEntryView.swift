import SwiftUI
import SwiftData
import PhotosUI

struct ManualMealEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var appState: AppState

    @State private var name = ""
    @State private var calories = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var confirmZeroSave = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Meal name", text: $name)
                TextField("Calories", text: $calories).keyboardType(.decimalPad)
                TextField("Protein (g)", text: $protein).keyboardType(.decimalPad)
                TextField("Carbs (g)", text: $carbs).keyboardType(.decimalPad)
                TextField("Fat (g)", text: $fat).keyboardType(.decimalPad)
            }
            .navigationTitle("Manual log")
            .alert("Save with 0 calories?", isPresented: $confirmZeroSave) {
                Button("Cancel", role: .cancel) {}
                Button("Save anyway") { save(confirmedZero: true) }
            } message: {
                Text("Larry thinks this food has calories. Check the Nutrition Facts label first.")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!isValid)
                }
            }
        }
    }

    private var parsedCalories: Double? {
        guard let c = Double(calories.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.isFinite, c >= 0, c <= 20_000 else { return nil }
        return c
    }

    private func parsedOptionalMacro(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }
        guard let v = Double(trimmed), v.isFinite, v >= 0, v <= 2_000 else { return nil }
        return v
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && parsedCalories != nil
            && parsedOptionalMacro(protein) != nil
            && parsedOptionalMacro(carbs) != nil
            && parsedOptionalMacro(fat) != nil
    }

    private func save(confirmedZero: Bool = false) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let c = parsedCalories,
              let p = parsedOptionalMacro(protein),
              let cb = parsedOptionalMacro(carbs),
              let f = parsedOptionalMacro(fat) else { return }
        if !confirmedZero, BarcodeNutritionChecks.needsZeroConfirmation(
            name: trimmedName, calories: c, protein: p, carbs: cb, fat: f
        ) {
            confirmZeroSave = true
            return
        }
        let payload = MealPayload(
            name: FoodItemNaming.stripDashes(trimmedName),
            calories: c,
            proteinG: p,
            carbsG: cb,
            fatG: f,
            isLabelBacked: true,
            source: .userProvided,
            confidence: .high
        )
        let inserted = MealLogging.insertReturningMeals(payload, into: context)
        if let snapshot = LarryReactionSnapshot.capturing(loggedMeals: inserted, in: context) {
            appState.presentLarryReaction(snapshot)
        }
        dismiss()
    }
}

import Foundation

// MARK: - Edit meal helpers (compact sheet)

/// Breakfast, lunch, dinner, or snack. Stored on the meal once the person picks one.
enum MealSlot: String, CaseIterable, Identifiable, Sendable {
    case breakfast, lunch, dinner, snack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: return "Breakfast"
        case .lunch: return "Lunch"
        case .dinner: return "Dinner"
        case .snack: return "Snack"
        }
    }

    var icon: String {
        switch self {
        case .breakfast: return "sunrise"
        case .lunch: return "sun.max"
        case .dinner: return "moon.stars"
        case .snack: return "takeoutbag.and.cup.and.straw"
        }
    }

    /// Guess from the time eaten when the meal has no saved type.
    static func inferred(from date: Date, calendar: Calendar = .current) -> MealSlot {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 4..<11: return .breakfast
        case 11..<15: return .lunch
        case 17..<22: return .dinner
        default: return .snack
        }
    }
}

/// Brand line and product name for the Edit meal header, without the brand repeated.
enum MealNameParts {
    struct Lines: Equatable {
        var brand: String?
        var title: String
    }

    static func split(name: String, brand: String?) -> Lines {
        let cleanName = FoodItemNaming.stripDashes(name).trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanBrand = brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var segments = cleanName
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if cleanBrand.isEmpty, segments.count >= 2, segments[0].count <= 28,
           !segments[0].contains(where: \.isNumber) {
            cleanBrand = segments[0]
            segments.removeFirst()
        }
        guard !cleanBrand.isEmpty else {
            return Lines(brand: nil, title: cleanName.isEmpty ? "Meal" : cleanName)
        }

        let brandKey = cleanBrand.lowercased()
        // "Trubar, Trubar Protein Bar, Oh Oh Cookie Dough" repeats the brand as its own segment.
        while segments.count > 1, segments[0].lowercased() == brandKey {
            segments.removeFirst()
        }
        if segments.count > 1, segments[0].lowercased().hasPrefix(brandKey + " ") {
            segments[0] = String(segments[0].dropFirst(cleanBrand.count)).trimmingCharacters(in: .whitespaces)
        } else if segments.count == 1, segments[0].lowercased().hasPrefix(brandKey + " ") {
            let rest = String(segments[0].dropFirst(cleanBrand.count)).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { segments[0] = rest }
        }
        let title = segments.joined(separator: ", ")
        return Lines(brand: cleanBrand, title: title.isEmpty ? cleanBrand : title)
    }

    /// Joins an edited brand and title back into the stored "Brand, Name" form.
    static func storedName(brand: String?, title: String) -> String {
        let b = brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if b.isEmpty { return t }
        if t.isEmpty { return b }
        if t.lowercased().contains(b.lowercased()) { return t }
        return "\(b), \(t)"
    }
}

/// Where the meal's numbers came from, shown as a small tag.
enum MealSourceTag {
    struct Tag: Equatable {
        var text: String
        var icon: String
    }

    static func tag(barcode: String?, hasPhoto: Bool, source: String?, isEstimate: Bool) -> Tag {
        if let barcode, !barcode.isEmpty { return Tag(text: "Barcode", icon: "barcode") }
        if hasPhoto { return Tag(text: "Photo", icon: "camera") }
        if isEstimate { return Tag(text: "Estimate", icon: "sparkles") }
        switch source {
        case MacroTrackingEngine.NutritionSource.userLabel.rawValue:
            return Tag(text: "Label", icon: "doc.text.magnifyingglass")
        case MacroTrackingEngine.NutritionSource.userProvided.rawValue:
            return Tag(text: "Manual", icon: "keyboard")
        default:
            return Tag(text: "Logged", icon: "fork.knife")
        }
    }
}

/// Larry's take on one meal, from its macros alone. No network, same input gives the same line.
enum MealLarryReaction {
    static func line(name: String, calories: Double, proteinG: Double, carbsG: Double, fatG: Double) -> String {
        let cal = max(0, calories)
        let protein = max(0, proteinG)
        let p = Int(protein.rounded())
        let c = Int(cal.rounded())
        let proteinShare = cal > 0 ? protein * 4 / cal : 0
        let lower = name.lowercased()
        let treat = ["cookie", "candy", "cake", "donut", "doughnut", "ice cream", "blizzard", "chocolate", "dessert", "brownie"]
            .contains { lower.contains($0) }

        if cal <= 0 && protein <= 0 {
            return "Zero calories? Either it's water or the label is lying. Check it, chud."
        }
        if cal >= 1000 {
            return "\(c) calories in one go? That's not a meal, that's a side quest. Own it and adjust."
        }
        if protein <= 8, cal > 0, proteinShare < 0.30 {
            if treat || lower.contains("bar") {
                return "\(p)g of protein? That's a cookie in a gym costume."
            }
            return "\(p)g of protein for \(c) calories? That's a snack wearing a disguise, chud."
        }
        if LarryJunkFood.goesStraightToTheThighs(name),
           LarryQuoteBank.isDecentProtein(calories: cal, protein: protein) {
            return LarryJunkFood.thighLine
        }
        if LarryQuoteBank.isDecentProtein(calories: cal, protein: protein) {
            return "\(p)g of protein. " + LarryQuoteBank.grudgingProteinLine(for: name)
        }
        if cal >= 700 {
            return "\(c) calories. Bold move. Make the rest of the day count."
        }
        if proteinShare < 0.12, cal >= 200 {
            return "\(c) calories and only \(p)g of protein. The macros have questions."
        }
        if protein >= 15 {
            return "\(p)g of protein. I suppose that's something. Don't expect a parade."
        }
        return "\(c) calories, \(p)g protein. Logged. I'm watching you, little buddy."
    }
}

/// Servings math and labels for the Edit meal sheet.
enum MealServingsMath {
    static let chips: [Double] = [0.25, 0.5, 0.75, 1, 1.5]
    static let range: ClosedRange<Double> = 0.25...20

    static func clamp(_ value: Double) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    static func label(_ value: Double) -> String {
        let whole = floor(value)
        let frac = value - whole
        let fractionText: String?
        if abs(frac - 0.25) < 0.01 { fractionText = "\u{00BC}" }
        else if abs(frac - 0.5) < 0.01 { fractionText = "\u{00BD}" }
        else if abs(frac - 0.75) < 0.01 { fractionText = "\u{00BE}" }
        else { fractionText = nil }
        if let fractionText {
            return whole == 0 ? fractionText : "\(Int(whole))\(fractionText)"
        }
        if abs(value - value.rounded()) < 0.001 { return String(Int(value.rounded())) }
        return String(format: "%g", (value * 100).rounded() / 100)
    }

    /// "1 1/2" or "0.5" typed by the person.
    static func parse(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "\u{00BC}", with: "0.25")
            .replacingOccurrences(of: "\u{00BD}", with: "0.5")
            .replacingOccurrences(of: "\u{00BE}", with: "0.75")
            .replacingOccurrences(of: ",", with: ".")
        if let v = Double(t), v.isFinite, v > 0 { return v }
        return nil
    }
}

// MARK: - Edit meal (compact sheet, mockup C plus Larry's reaction)

/// Working copy of a meal. Nothing touches the stored meal until Save changes.
struct MealEditDraft: Equatable {
    var name: String
    var brand: String?
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var servings: Double
    var loggedAt: Date
    var slot: MealSlot
    var barcode: String?
    var productImageURL: String?
    var photoData: Data?
    var unit: String?
    var source: String?
    var confidence: String?
    var isEstimate: Bool

    init(meal: Meal) {
        name = meal.name
        brand = meal.brand
        calories = meal.calories
        proteinG = meal.proteinG
        carbsG = meal.carbsG
        fatG = meal.fatG
        servings = max(meal.quantity ?? 1, 0.25)
        loggedAt = meal.loggedAt
        slot = meal.mealType.flatMap(MealSlot.init(rawValue:)) ?? MealSlot.inferred(from: meal.loggedAt)
        barcode = meal.barcode
        productImageURL = meal.productImageURL
        photoData = meal.photoData
        unit = meal.unit
        source = meal.nutritionSource
        confidence = meal.nutritionConfidence
        isEstimate = meal.isEstimate
    }

    var totals: MacroTotals {
        MacroTotals(calories: calories, proteinG: proteinG, carbsG: carbsG, fatG: fatG)
    }

    mutating func setServings(_ newValue: Double) {
        let target = MealServingsMath.clamp(newValue)
        guard abs(target - servings) > 0.0001 else { return }
        let scaled = MacroTrackingEngine.scaledForQuantityChange(totals, from: max(servings, 0.0001), to: target)
        calories = scaled.calories
        proteinG = scaled.proteinG
        carbsG = scaled.carbsG
        fatG = scaled.fatG
        servings = target
    }

    /// Replaces the food with a barcode or photo result, keeping the time and meal type.
    mutating func replace(with payload: MealPayload, photo: Data?) {
        name = payload.source == .userProvided
            ? FoodItemNaming.stripDashes(payload.name)
            : FoodItemNaming.canonicalName(for: payload.name)
        brand = payload.brand
        let totals = FoodAnalysisService.userFacingTotals(from: payload)
        calories = totals.calories
        proteinG = totals.proteinG
        carbsG = totals.carbsG
        fatG = totals.fatG
        servings = max(payload.quantity, 0.25)
        unit = payload.unit
        barcode = payload.barcode
        productImageURL = payload.imageURL
        photoData = photo
        source = payload.source.rawValue
        confidence = payload.confidence.rawValue
        isEstimate = payload.confidence != .high
    }

    func apply(to meal: Meal) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { meal.name = FoodItemNaming.stripDashes(trimmed) }
        meal.brand = brand
        meal.calories = calories
        meal.proteinG = proteinG
        meal.carbsG = carbsG
        meal.fatG = fatG
        meal.quantity = servings
        meal.loggedAt = loggedAt
        meal.mealType = slot.rawValue
        meal.barcode = barcode
        meal.productImageURL = productImageURL
        meal.photoData = photoData
        meal.unit = unit
        meal.nutritionSource = source
        meal.nutritionConfidence = confidence
        meal.isEstimate = isEstimate
    }
}

private enum MealMacroField: String, Identifiable, CaseIterable {
    case calories, protein, carbs, fat
    var id: String { rawValue }
    var title: String {
        switch self {
        case .calories: return "Calories"
        case .protein: return "Protein"
        case .carbs: return "Carbs"
        case .fat: return "Fat"
        }
    }
    var unit: String { self == .calories ? "cal" : "g" }
    var tint: Color {
        switch self {
        case .calories: return BrandTheme.magenta
        case .protein: return Color(red: 0.30, green: 0.62, blue: 1.0)
        case .carbs: return Color(red: 0.25, green: 0.80, blue: 0.95)
        case .fat: return Color(red: 0.66, green: 0.48, blue: 0.98)
        }
    }
    var limit: Double { self == .calories ? 20_000 : 2_000 }
}

struct MealEditView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Bindable var meal: Meal

    @State private var draft: MealEditDraft?
    @State private var original: MealEditDraft?
    @State private var editingField: MealMacroField?
    @State private var fieldText = ""
    @State private var showCustomServings = false
    @State private var customServingsText = ""
    @State private var showTimePicker = false
    @State private var showNameEditor = false
    @State private var editBrand = ""
    @State private var editTitle = ""
    @State private var confirmDelete = false
    @State private var confirmDiscard = false

    @State private var showBarcodeScanner = false
    @State private var showManualBarcode = false
    @State private var manualBarcode = ""
    @State private var isLookingUp = false
    @State private var fixMessage: String?
    @State private var reviewBarcode: ReviewBarcode?
    @State private var confirmZeroSave = false

    private struct ReviewBarcode: Identifiable {
        let id = UUID()
        let product: BarcodeProductResult
    }

    @State private var showPhotoChoice = false
    @State private var showPhotoCamera = false
    @State private var showPhotoLibrary = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photoToFix: FixPhoto?

    private struct FixPhoto: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    private let cyan = Color(red: 0.20, green: 0.85, blue: 0.95)

    private var current: MealEditDraft {
        draft ?? MealEditDraft(meal: meal)
    }

    private var hasChanges: Bool {
        guard let draft, let original else { return false }
        return draft != original
    }

    var body: some View {
        NavigationStack {
            ZStack {
                HomeDarkBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        header
                        timeAndTypeRow
                        larryCard
                        servingsCard
                        nutritionSection
                        quickFixes
                        if let fixMessage {
                            Text(fixMessage)
                                .font(.footnote)
                                .foregroundStyle(BrandTheme.magenta)
                                .accessibilityIdentifier("editMealFixMessage")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Edit meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { cancel() }
                        .foregroundStyle(BrandTheme.homePrimaryText)
                        .accessibilityIdentifier("editMealCancel")
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground { HomeDarkBackground() }
        .interactiveDismissDisabled(hasChanges)
        .onAppear {
            guard draft == nil else { return }
            let start = MealEditDraft(meal: meal)
            draft = start
            original = start
        }
        .alert(editingField.map { "Edit \($0.title.lowercased())" } ?? "Edit", isPresented: Binding(
            get: { editingField != nil },
            set: { if !$0 { editingField = nil } }
        )) {
            TextField("Amount", text: $fieldText)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) { editingField = nil }
            Button("Done") { commitFieldEdit() }
        } message: {
            Text("Enter the amount for \(MealServingsMath.label(current.servings)) serving\(current.servings == 1 ? "" : "s").")
        }
        .alert("Custom servings", isPresented: $showCustomServings) {
            TextField("Servings", text: $customServingsText)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) {}
            Button("Set") {
                if let v = MealServingsMath.parse(customServingsText) {
                    setServings(v)
                }
            }
        } message: {
            Text("How many servings did you have?")
        }
        .alert("Edit name", isPresented: $showNameEditor) {
            TextField("Brand", text: $editBrand)
            TextField("Name", text: $editTitle)
            Button("Cancel", role: .cancel) {}
            Button("Done") {
                let title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty || !editBrand.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                let brand = editBrand.trimmingCharacters(in: .whitespacesAndNewlines)
                draft?.brand = brand.isEmpty ? nil : brand
                draft?.name = MealNameParts.storedName(brand: brand, title: title)
            }
        }
        .alert("Enter barcode", isPresented: $showManualBarcode) {
            TextField("Barcode", text: $manualBarcode)
                .keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Look up") { lookUpBarcode(manualBarcode) }
        } message: {
            Text("Type the barcode to replace this meal.")
        }
        .sheet(isPresented: $showTimePicker) {
            timePickerSheet
        }
        .fullScreenCover(isPresented: $showBarcodeScanner) {
            BarcodeScannerView { code in
                lookUpBarcode(code)
            }
        }
        .fullScreenCover(isPresented: $showPhotoCamera) {
            CameraCaptureView { image in
                photoToFix = FixPhoto(image: image)
            }
        }
        .photosPicker(isPresented: $showPhotoLibrary, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    photoToFix = FixPhoto(image: image)
                }
                pickedPhoto = nil
            }
        }
        .sheet(item: $photoToFix) { fix in
            MealConfirmView(image: fix.image, onReplace: { payload, photo in
                draft?.replace(with: payload, photo: photo)
                fixMessage = nil
            })
        }
        .confirmationDialog("Fix with photo", isPresented: $showPhotoChoice, titleVisibility: .visible) {
            if RuntimeEnvironment.isCameraAvailable {
                Button("Take a photo") { showPhotoCamera = true }
            }
            Button("Choose from library") { showPhotoLibrary = true }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this meal?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete meal", role: .destructive) {
                context.delete(meal)
                try? context.save()
                dismiss()
            }
            Button("Keep it", role: .cancel) {}
        }
        .sheet(item: $reviewBarcode) { review in
            BarcodeMealConfirmView(
                barcode: review.product.barcode,
                initialProduct: review.product,
                onReplace: { payload in
                    draft?.replace(with: payload, photo: nil)
                    fixMessage = payload.assumptions.filter { $0.hasPrefix("Data from") || $0.hasPrefix("Estimated by") }.first
                }
            ) {}
        }
        .alert("Save with 0 calories?", isPresented: $confirmZeroSave) {
            Button("Cancel", role: .cancel) {}
            Button("Save anyway") { save(confirmedZero: true) }
        } message: {
            Text("Larry thinks this food has calories. Check the Nutrition Facts label first.")
        }
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
    }

    // MARK: Header

    private var header: some View {
        let lines = MealNameParts.split(name: current.name, brand: current.brand)
        let tag = MealSourceTag.tag(
            barcode: current.barcode,
            hasPhoto: current.photoData != nil,
            source: current.source,
            isEstimate: current.isEstimate
        )
        return HStack(alignment: .top, spacing: 14) {
            thumbnail
            VStack(alignment: .leading, spacing: 6) {
                if let brand = lines.brand {
                    Text(brand)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(cyan)
                        .lineLimit(1)
                        .accessibilityIdentifier("editMealBrand")
                }
                Text(lines.title)
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(BrandTheme.homePrimaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("editMealProductName")
                Label(tag.text, systemImage: tag.icon)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(BrandTheme.teal.opacity(0.18), in: Capsule())
                    .overlay(Capsule().stroke(BrandTheme.teal.opacity(0.35), lineWidth: 1))
                    .foregroundStyle(BrandTheme.teal)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                editBrand = lines.brand ?? ""
                editTitle = lines.title
                showNameEditor = true
            } label: {
                Image(systemName: "pencil")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandTheme.homeSecondaryText)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .accessibilityLabel("Edit meal name")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editMealHeader")
    }

    private var thumbnail: some View {
        Group {
            if let data = current.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let raw = current.productImageURL, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFit().padding(6)
                    } else {
                        placeholderArt
                    }
                }
            } else {
                placeholderArt
            }
        }
        .frame(width: 76, height: 76)
        .background(BrandTheme.purple.opacity(0.25))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(BrandTheme.purple.opacity(0.5), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private var placeholderArt: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.36, green: 0.18, blue: 0.58), Color(red: 0.20, green: 0.10, blue: 0.34)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            FoodSymbolIcon(name: current.name, size: 34)
        }
    }

    // MARK: Time and meal type

    private var timeAndTypeRow: some View {
        HStack(spacing: 10) {
            Button {
                showTimePicker = true
            } label: {
                Label(timeLabel, systemImage: "clock")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
            }
            .foregroundStyle(BrandTheme.homePrimaryText)
            .accessibilityLabel("Time eaten, \(timeLabel)")
            .accessibilityHint("Changes when you ate this")
            .accessibilityIdentifier("editMealTime")

            Menu {
                ForEach(MealSlot.allCases) { slot in
                    Button {
                        draft?.slot = slot
                    } label: {
                        if slot == current.slot {
                            Label(slot.title, systemImage: "checkmark")
                        } else {
                            Text(slot.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: current.slot.icon)
                    Text(current.slot.title)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
            }
            .foregroundStyle(BrandTheme.homePrimaryText)
            .accessibilityLabel("Meal type, \(current.slot.title)")
            .accessibilityIdentifier("editMealType")
        }
    }

    private var timeLabel: String {
        let time = current.loggedAt.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(current.loggedAt) { return "Today, \(time)" }
        if Calendar.current.isDateInYesterday(current.loggedAt) { return "Yesterday, \(time)" }
        return "\(current.loggedAt.formatted(.dateTime.month(.abbreviated).day())), \(time)"
    }

    private var timePickerSheet: some View {
        NavigationStack {
            ZStack {
                HomeDarkBackground()
                DatePicker(
                    "Time eaten",
                    selection: Binding(
                        get: { current.loggedAt },
                        set: { newValue in
                            let old = current.slot
                            let wasInferred = meal.mealType == nil && old == MealSlot.inferred(from: current.loggedAt)
                            draft?.loggedAt = newValue
                            if wasInferred { draft?.slot = MealSlot.inferred(from: newValue) }
                        }
                    ),
                    in: ...Date().addingTimeInterval(60 * 60 * 24),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.graphical)
                .tint(BrandTheme.magenta)
                .padding()
            }
            .navigationTitle("Time eaten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showTimePicker = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    // MARK: Larry

    private var larryCard: some View {
        let line = MealLarryReaction.line(
            name: current.name,
            calories: current.calories,
            proteinG: current.proteinG,
            carbsG: current.carbsG,
            fatG: current.fatG
        )
        return HStack(alignment: .center, spacing: 12) {
            Image("LarryMcQuade")
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(Circle())
                .overlay(Circle().stroke(BrandTheme.magenta.opacity(0.6), lineWidth: 1.5))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("LARRY SAYS")
                    .font(.caption.weight(.heavy))
                    .tracking(0.8)
                    .foregroundStyle(cyan)
                Text(line)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(BrandTheme.homePrimaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(
                    colors: [BrandTheme.purple.opacity(0.45), BrandTheme.magenta.opacity(0.18)],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(BrandTheme.purple.opacity(0.55), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Larry says \(line)")
        .accessibilityIdentifier("editMealLarrySays")
    }

    // MARK: Servings

    private var servingsBinding: Binding<Double> {
        Binding(
            get: { current.servings },
            set: { setServings($0) }
        )
    }

    private func setServings(_ value: Double) {
        guard var d = draft else { return }
        d.setServings(value)
        draft = d
        HomeHaptics.soft()
    }

    private var servingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Servings")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(BrandTheme.homePrimaryText)
                    Text(servingSubtitle)
                        .font(.caption)
                        .foregroundStyle(BrandTheme.homeSecondaryText)
                }
                Spacer()
                HStack(spacing: 0) {
                    Button {
                        setServings(current.servings - 0.25)
                    } label: {
                        Image(systemName: "minus")
                            .font(.headline.weight(.bold))
                            .frame(width: 44, height: 40)
                    }
                    .disabled(current.servings <= MealServingsMath.range.lowerBound)
                    .accessibilityLabel("Decrease servings")

                    Text(MealServingsMath.label(current.servings))
                        .font(.title3.weight(.heavy))
                        .monospacedDigit()
                        .frame(minWidth: 44)
                        .accessibilityLabel("\(MealServingsMath.label(current.servings)) servings")
                        .accessibilityIdentifier("editMealServingsValue")

                    Button {
                        setServings(current.servings + 0.25)
                    } label: {
                        Image(systemName: "plus")
                            .font(.headline.weight(.bold))
                            .frame(width: 44, height: 40)
                    }
                    .disabled(current.servings >= MealServingsMath.range.upperBound)
                    .accessibilityLabel("Increase servings")
                }
                .foregroundStyle(BrandTheme.homePrimaryText)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 8) {
                ForEach(MealServingsMath.chips, id: \.self) { chip in
                    servingChip(
                        title: MealServingsMath.label(chip),
                        selected: abs(current.servings - chip) < 0.001
                    ) { setServings(chip) }
                }
                servingChip(
                    title: "Custom",
                    selected: !MealServingsMath.chips.contains { abs(current.servings - $0) < 0.001 },
                    dashed: true
                ) {
                    customServingsText = MealServingsMath.label(current.servings)
                    showCustomServings = true
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private var servingSubtitle: String {
        let unit = (current.unit ?? "serving").trimmingCharacters(in: .whitespaces)
        if unit.isEmpty || unit.lowercased() == "serving" || unit.lowercased() == "servings" {
            return "Macros scale with servings"
        }
        return "1 serving = 1 \(unit)"
    }

    private func servingChip(title: String, selected: Bool, dashed: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(selected ? Color.white : BrandTheme.homePrimaryText.opacity(0.9))
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(selected
                              ? AnyShapeStyle(LinearGradient(colors: [BrandTheme.purple, BrandTheme.magenta], startPoint: .topLeading, endPoint: .bottomTrailing))
                              : AnyShapeStyle(Color.white.opacity(0.06)))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(selected ? Color.clear : Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: dashed ? [4, 3] : []))
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) servings")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Nutrition

    private var nutritionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Nutrition")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(BrandTheme.homePrimaryText)
                Spacer()
                Text("Tap a tile to edit")
                    .font(.caption)
                    .foregroundStyle(BrandTheme.homeSecondaryText)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(MealMacroField.allCases) { field in
                    macroTile(field)
                }
            }
        }
    }

    private func value(for field: MealMacroField) -> Double {
        switch field {
        case .calories: return current.calories
        case .protein: return current.proteinG
        case .carbs: return current.carbsG
        case .fat: return current.fatG
        }
    }

    private func macroTile(_ field: MealMacroField) -> some View {
        let v = value(for: field)
        let shown = field == .calories ? Int(v.rounded()).formatted(.number.grouping(.automatic)) : String(Int(v.rounded()))
        return Button {
            fieldText = field == .calories ? String(Int(v.rounded())) : String(format: "%g", (v * 10).rounded() / 10)
            editingField = field
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(field.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(field.tint)
                    Spacer()
                    Image(systemName: "pencil")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BrandTheme.homeSecondaryText)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(shown)
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(BrandTheme.homePrimaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(field.unit)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BrandTheme.homeSecondaryText)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(field.title), \(shown) \(field == .calories ? "calories" : "grams")")
        .accessibilityHint("Edits this value")
        .accessibilityIdentifier("editMealTile_\(field.rawValue)")
    }

    // MARK: Quick fixes

    private var quickFixes: some View {
        HStack(spacing: 12) {
            quickFixButton(title: isLookingUp ? "Looking up..." : "Rescan barcode", icon: "barcode.viewfinder", id: "editMealRescan") {
                fixMessage = nil
                if RuntimeEnvironment.isCameraAvailable {
                    showBarcodeScanner = true
                } else {
                    manualBarcode = ""
                    showManualBarcode = true
                }
            }
            quickFixButton(title: "Fix with photo", icon: "camera", id: "editMealFixPhoto") {
                fixMessage = nil
                showPhotoChoice = true
            }
        }
    }

    private func quickFixButton(title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(cyan)
                .background(cyan.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(cyan.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isLookingUp)
        .accessibilityIdentifier(id)
    }

    private func lookUpBarcode(_ code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isLookingUp = true
        fixMessage = nil
        Task {
            defer { isLookingUp = false }
            do {
                let product = try await OpenFoodFactsService.lookup(barcode: trimmed)
                let d = product.nutrition
                if d.source == .unknown {
                    fixMessage = "Couldn't find nutrition for that barcode. Your meal is unchanged. Use Fix with photo to read the label."
                    return
                }
                if !d.isComplete || d.unknownServing || d.suspicious || d.isEstimate {
                    reviewBarcode = ReviewBarcode(product: product)
                    return
                }
                draft?.replace(with: product.payload(), photo: nil)
                if d.source != .openFoodFacts || !d.warnings.isEmpty {
                    fixMessage = ([product.sourceNote] + d.warnings).joined(separator: " ")
                }
            } catch is CancellationError {
                return
            } catch {
                fixMessage = "Couldn't find that barcode. Your meal is unchanged."
            }
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                confirmDelete = true
            } label: {
                Label("Delete", systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .foregroundStyle(BrandTheme.homePrimaryText.opacity(0.85))
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
            }
            .accessibilityLabel("Delete")
            .accessibilityIdentifier("editMealDelete")

            Button {
                save()
            } label: {
                Label("Save changes", systemImage: "checkmark")
                    .font(.headline.weight(.heavy))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .foregroundStyle(.white)
                    .background(
                        LinearGradient(colors: [Color(red: 0.55, green: 0.25, blue: 0.98), BrandTheme.magenta], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
            }
            .accessibilityIdentifier("editMealSave")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    // MARK: Actions

    private func commitFieldEdit() {
        defer { editingField = nil }
        guard let field = editingField else { return }
        let text = fieldText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(text), v.isFinite, v >= 0, v <= field.limit else { return }
        switch field {
        case .calories: draft?.calories = v
        case .protein: draft?.proteinG = v
        case .carbs: draft?.carbsG = v
        case .fat: draft?.fatG = v
        }
    }

    private func cancel() {
        if hasChanges {
            confirmDiscard = true
        } else {
            dismiss()
        }
    }

    private func save(confirmedZero: Bool = false) {
        guard let draft else { dismiss(); return }
        var pending = draft
        // Include a value that is still being typed in a nutrition tile.
        if let field = editingField {
            let text = fieldText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            if let v = Double(text), v.isFinite, v >= 0, v <= field.limit {
                switch field {
                case .calories: pending.calories = v
                case .protein: pending.proteinG = v
                case .carbs: pending.carbsG = v
                case .fat: pending.fatG = v
                }
            }
        }
        let changedNutrition = original?.calories != pending.calories || original?.name != pending.name
            || original?.barcode != pending.barcode
        if !confirmedZero, changedNutrition,
           BarcodeNutritionChecks.needsZeroConfirmation(
               name: pending.name, calories: pending.calories,
               protein: pending.proteinG, carbs: pending.carbsG, fat: pending.fatG
           ) {
            confirmZeroSave = true
            return
        }
        draft.apply(to: meal)
        try? context.save()
        HomeHaptics.success()
        dismiss()
    }
}
