import SwiftUI
import SwiftData
import PhotosUI

/// Sheet payload so the scanned code is not lost when the camera cover dismisses.
struct PendingBarcodeScan: Identifiable, Hashable {
    let id = UUID()
    let code: String

    init(_ code: String = "") {
        self.code = code.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct BarcodeMealConfirmView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var appState: AppState

    let barcode: String
    var onSaved: (() -> Void)?

    @State private var manualBarcode: String
    @State private var product: BarcodeProductResult?
    @State private var servings: Double = 1
    @State private var isLoading: Bool
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var amountText = "100"
    @State private var productNameQuery = ""
    @State private var showPhotoChoice = false
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var editingNutrition = false
    @State private var editName = ""
    @State private var editValues = ["", "", "", ""]
    @State private var confirmSave = false

    /// When set (Edit meal's "Fix with photo" found a barcode), saving hands the product back instead of logging a new meal.
    var onReplace: ((MealPayload) -> Void)? = nil

    init(barcode: String, initialProduct: BarcodeProductResult? = nil, onReplace: ((MealPayload) -> Void)? = nil, onSaved: (() -> Void)? = nil) {
        self.barcode = barcode
        self.onSaved = onSaved
        self.onReplace = onReplace
        let trimmed = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        _manualBarcode = State(initialValue: trimmed)
        _isLoading = State(initialValue: !trimmed.isEmpty && initialProduct == nil)
        _product = State(initialValue: initialProduct)
        _hasLoaded = State(initialValue: initialProduct != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if product == nil && !isLoading {
                    barcodeSection
                }

                if isLoading {
                    Section {
                        ProgressView("Looking up nutrition…")
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }

                if let product {
                    productSection(product)
                    if !product.nutrition.warnings.isEmpty || product.nutrition.isMissing {
                        warningSection(product)
                    }
                    servingSection(product)
                    nutritionSection(product)
                    correctionSection(product)
                    Section {
                        Text(product.sourceNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("scanResultSource")
                    }
                }
            }
            .navigationTitle("Scan result")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { requestSave() }
                        .disabled(!canSave)
                }
            }
            .task {
                guard !hasLoaded else { return }
                hasLoaded = true
                manualBarcode = barcode
                if !barcode.isEmpty {
                    await lookup(barcode: barcode)
                }
            }
            .confirmationDialog("Fix with photo", isPresented: $showPhotoChoice, titleVisibility: .visible) {
                if RuntimeEnvironment.isCameraAvailable {
                    Button("Take a photo") { showCamera = true }
                }
                Button("Choose from library") { showLibrary = true }
                Button("Cancel", role: .cancel) {}
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraCaptureView { image in
                    Task { await readLabel(image) }
                }
            }
            .photosPicker(isPresented: $showLibrary, selection: $pickedPhoto, matching: .images)
            .onChange(of: pickedPhoto) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        await readLabel(image)
                    } else {
                        errorMessage = "Couldn't open that photo. Try another one."
                    }
                    pickedPhoto = nil
                }
            }
            .alert("Check nutrition before saving", isPresented: $confirmSave) {
                Button("Cancel", role: .cancel) {}
                Button("Save anyway") { save() }
            } message: {
                if scaledMacros.calories <= 0 {
                    Text("This will log 0 calories for \(product?.name ?? "this food"). Larry thinks you should check the label first.")
                } else {
                    Text("Some nutrition values look off or came from an estimate. Check the label, or save these values anyway.")
                }
            }
        }
    }

    private var barcodeSection: some View {
        Section("Barcode") {
            if !barcode.isEmpty {
                Text("Scanned: \(BarcodeNormalization.normalizedBarcode(barcode))")
                    .font(.headline)
                Text(errorMessage ?? "Looking up this product failed. Try again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Look up again") {
                    Task { await lookup(barcode: barcode) }
                }
            } else {
                TextField("Enter barcode", text: $manualBarcode)
                    .keyboardType(.numberPad)
                Button("Look up product") {
                    Task { await lookup(barcode: manualBarcode) }
                }
                .disabled(manualBarcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }
        }
    }

    private func productSection(_ product: BarcodeProductResult) -> some View {
        Section {
            if let url = product.imageURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 160)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    default:
                        EmptyView()
                    }
                }
            }
            Text(product.name)
                .font(.headline)
            if !product.barcode.isEmpty {
                Text("Barcode: \(product.barcode)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func warningSection(_ product: BarcodeProductResult) -> some View {
        Section {
            ForEach(product.nutrition.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if product.nutrition.source == .unknown {
                Text("No nutrition yet. Tell me what it is, or snap the Nutrition Facts label.")
                    .font(.subheadline)
            }
            if product.nutrition.isMissing || product.nutrition.source == .unknown {
                TextField("Brand and product name", text: $productNameQuery)
                Button("Find nutrition by name") {
                    Task { await lookupByName(productNameQuery) }
                }
                .disabled(productNameQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }
        }
    }

    private func servingSection(_ product: BarcodeProductResult) -> some View {
        Section("Servings") {
            if product.nutrition.unknownServing {
                Text("Serving size unknown. The database only lists nutrition per 100 \(product.nutrition.amountUnit). Choose how much you ate.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Amount")
                    TextField("100", text: $amountText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("scanResultAmount")
                    Text(product.nutrition.amountUnit)
                }
                .onChange(of: amountText) { _, text in
                    if let amount = Self.number(text), amount > 0, amount <= 5000 {
                        servings = amount / 100
                    }
                }
                HStack {
                    ForEach([25, 50, 100, 200], id: \.self) { amount in
                        Button("\(amount) \(product.nutrition.amountUnit)") {
                            amountText = String(amount)
                            servings = Double(amount) / 100
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)
                    }
                }
            } else {
                Stepper(value: $servings, in: 0.25...20, step: 0.25) {
                    Text(servingLabel(for: product))
                }
            }
        }
    }

    private func nutritionSection(_ product: BarcodeProductResult) -> some View {
        Section {
            if editingNutrition {
                TextField("Product name", text: $editName)
                ForEach(0..<4, id: \.self) { i in
                    HStack {
                        Text(["Calories", "Protein", "Carbs", "Fat"][i])
                        TextField("Unknown", text: $editValues[i])
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        if i > 0 { Text("g").foregroundStyle(.secondary) }
                    }
                }
                Text("Enter the values for one serving.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Use these values") { applyEdits() }
                    .disabled(!validEdits)
                Button("Cancel editing", role: .cancel) { editingNutrition = false }
            } else {
                let m = scaledMacros
                LabeledContent("Calories", value: display("Calories", product, m.calories, ""))
                LabeledContent("Protein", value: display("Protein", product, m.proteinG, " g"))
                LabeledContent("Carbs", value: display("Carbs", product, m.carbsG, " g"))
                LabeledContent("Fat", value: display("Fat", product, m.fatG, " g"))
                Button(product.nutrition.isComplete ? "Edit nutrition" : "Enter nutrition") {
                    beginEditing(product)
                }
                .disabled(isLoading)
            }
        } header: {
            Text("Nutrition")
        }
    }

    private func correctionSection(_ product: BarcodeProductResult) -> some View {
        Section {
            Button {
                showPhotoChoice = true
            } label: {
                Label("Fix with photo", systemImage: "camera")
            }
            .disabled(isLoading)
            .accessibilityIdentifier("scanResultFixPhoto")

            if let url = product.nutrition.labelImageURL {
                Button {
                    Task { await readDatabaseLabel(url) }
                } label: {
                    Label("Read database nutrition label", systemImage: "doc.text.viewfinder")
                }
                .disabled(isLoading)
            }

            let code = product.barcode.isEmpty ? barcode : product.barcode
            if !code.isEmpty && (product.nutrition.isEstimate || !product.nutrition.isComplete) {
                Button("Look up again") {
                    Task { await lookup(barcode: code) }
                }
                .disabled(isLoading)
            }
        } footer: {
            if product.nutrition.isEstimate || !product.nutrition.isComplete || !product.nutrition.warnings.isEmpty {
                Text("Snap the Nutrition Facts label to replace these values with the printed numbers.")
            }
        }
    }

    private var validAmount: Bool {
        guard product?.nutrition.unknownServing == true else { return true }
        guard let amount = Self.number(amountText) else { return false }
        return amount > 0 && amount <= 5000
    }

    private var canSave: Bool {
        guard let product, !isLoading, !editingNutrition, validAmount else { return false }
        return product.nutrition.isComplete
    }

    private func display(_ key: String, _ product: BarcodeProductResult, _ value: Double, _ unit: String) -> String {
        if product.nutrition.missing.contains(key) { return "Unknown" }
        return "\(Int(value.rounded()))\(unit)"
    }

    private var scaledMacros: MacroTotals {
        guard let product else { return MacroTotals() }
        return MacroTotals(
            calories: product.perServing.calories * servings,
            proteinG: product.perServing.proteinG * servings,
            carbsG: product.perServing.carbsG * servings,
            fatG: product.perServing.fatG * servings
        )
    }

    private func servingLabel(for product: BarcodeProductResult) -> String {
        let count = servings.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", servings)
            : String(format: "%.2f", servings)

        if let description = product.servingDescription, !description.isEmpty {
            return "\(count) × \(description)"
        }
        return "\(count) serving\(servings == 1 ? "" : "s")"
    }

    private func setProduct(_ value: BarcodeProductResult?) {
        product = value
        servings = 1
        amountText = "100"
        editingNutrition = false
        if let value, value.name != "Packaged food" {
            productNameQuery = BarcodeNutritionResolver.searchQuery(name: value.name, brand: value.brand)
        }
    }

    private func lookup(barcode: String) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let recognized = BarcodeNormalization.normalizedBarcode(barcode)
        do {
            setProduct(try await OpenFoodFactsService.lookup(barcode: barcode))
        } catch is CancellationError {
            return
        } catch {
            if product == nil {
                var d = BarcodeNutritionDetails()
                d.source = .unknown
                d.missing = ["Calories", "Protein", "Carbs", "Fat"]
                d.warnings = [error.localizedDescription]
                var placeholder = BarcodeProductResult(
                    barcode: recognized, name: "Packaged food", brand: nil,
                    servingDescription: nil, imageURL: nil,
                    perServing: MacroTotals(), servingQuantityMl: nil
                )
                placeholder.details = d
                if recognized.isEmpty {
                    errorMessage = "Enter a valid barcode."
                } else {
                    setProduct(placeholder)
                }
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func lookupByName(_ query: String) async {
        guard let current = product else { return }
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let resolver = BarcodeNutritionResolver.byName(name)
            let code = current.barcode.isEmpty ? "00000000" : current.barcode
            var found = try await resolver.resolve(barcode: code)
            if current.imageURL != nil {
                found = found.replacing(imageURL: current.imageURL)
            }
            setProduct(found)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func readLabel(_ image: UIImage) async {
        guard let current = product else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let updated = try await BarcodeLabelReader.read(image, product: current)
            setProduct(updated)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func readDatabaseLabel(_ url: URL) async {
        isLoading = true
        errorMessage = nil
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let image = UIImage(data: data) else { throw APIError.invalidResponse }
            await readLabel(image)
        } catch {
            isLoading = false
            errorMessage = "Couldn't load the database label. Take a photo or enter the values."
        }
    }

    private func beginEditing(_ product: BarcodeProductResult) {
        editName = product.name == "Packaged food" ? "" : product.name
        let m = product.perServing
        editValues = zip(["Calories", "Protein", "Carbs", "Fat"], [m.calories, m.proteinG, m.carbsG, m.fatG]).map {
            product.nutrition.missing.contains($0.0) ? "" : BarcodeNutritionParser.format($0.1)
        }
        editingNutrition = true
    }

    private var validEdits: Bool {
        guard !editName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return editValues.enumerated().allSatisfy { i, text in
            guard let n = Self.number(text) else { return false }
            return n >= 0 && n <= (i == 0 ? 20_000 : 2_000)
        }
    }

    private func applyEdits() {
        guard validEdits, let current = product else { return }
        let v = editValues.compactMap(Self.number)
        var d = BarcodeNutritionDetails()
        d.source = .manual
        d.unknownServing = current.nutrition.unknownServing
        d.amountUnit = current.nutrition.amountUnit
        d.servingAmount = current.nutrition.servingAmount
        let m = MacroTotals(calories: v[0], proteinG: v[1], carbsG: v[2], fatG: v[3])
        product = current.replacing(
            name: editName.trimmingCharacters(in: .whitespacesAndNewlines),
            perServing: m, details: d
        )
        editingNutrition = false
        errorMessage = nil
    }

    private static func number(_ text: String) -> Double? {
        guard let n = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")), n.isFinite else { return nil }
        return n
    }

    private func requestSave() {
        guard canSave, let product else { return }
        let m = scaledMacros
        let zero = BarcodeNutritionChecks.needsZeroConfirmation(
            name: product.name, calories: m.calories,
            protein: m.proteinG, carbs: m.carbsG, fat: m.fatG
        )
        if zero || product.nutrition.suspicious {
            confirmSave = true
        } else {
            save()
        }
    }

    private func save() {
        guard canSave, let product else { return }
        var payload = product.payload(servings: servings)
        if product.nutrition.unknownServing {
            payload.assumptions = [
                "Amount: \(BarcodeNutritionParser.format(servings * 100)) \(product.nutrition.amountUnit)",
                product.sourceNote
            ] + product.nutrition.warnings
        }
        if let onReplace {
            onReplace(payload)
            dismiss()
            return
        }
        let inserted = MealLogging.insertReturningMeals(payload, into: context)
        if let snapshot = LarryReactionSnapshot.capturing(loggedMeals: inserted, in: context) {
            appState.presentLarryReaction(snapshot)
        }
        onSaved?()
        dismiss()
    }
}
