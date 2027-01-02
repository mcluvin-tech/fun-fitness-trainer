import SwiftUI
import SwiftData
import UserNotifications

@main
struct FunFitnessTrainerApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        SupabaseService.shared.renewInBackgroundIfNeeded()
        UNUserNotificationCenter.current().delegate = LarryNotificationDelegate.shared
        if ProcessInfo.processInfo.arguments.contains("-UITestingSeeded") {
            Self.seedUITestDataIfNeeded()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .modelContainer(PersistenceController.shared.container)
                .onOpenURL { url in
                    if let token = ChallengeLink.token(from: url) {
                        appState.registerChallengeLink(token)
                        return
                    }
                    Task {
                        try? await SupabaseService.shared.handleOAuthCallback(url: url)
                    }
                }
                .task {
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("-UITesting") {
                        if args.contains("-UITestingSeeded") {
                            Self.seedUITestDataIfNeeded()
                        }
                        return
                    }
                    if appState.hasCompletedOnboarding {
                        TrackingCycleService.ensureStarted()
                        await LarryFridayReminder.requestPermissionIfNeeded()
                        #if DEBUG
                        if args.contains("-larryFridayPreview") {
                            LarryFridayReminder.schedulePreview(in: 10)
                        }
                        #endif
                    }
                    await HealthKitService.shared.bootstrapIfConnected()
                }
                .onChange(of: appState.hasCompletedOnboarding) { _, done in
                    guard done, !ProcessInfo.processInfo.arguments.contains("-UITesting") else { return }
                    Task { await LarryFridayReminder.requestPermissionIfNeeded() }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        SupabaseService.shared.renewInBackgroundIfNeeded()
                        Task {
                            await HealthKitService.shared.refreshToday()
                            await LarryFridayReminder.refreshScheduleIfAllowed()
                        }
                    }
                }
        }
    }

    private static func seedUITestDataIfNeeded() {
        MainActor.assumeIsolated {
        let ctx = PersistenceController.shared.container.mainContext
        let existingSettings = (try? ctx.fetch(FetchDescriptor<UserSettings>())) ?? []
        guard existingSettings.isEmpty else { return }
        let settings = UserSettings(
            sex: .male,
            age: 30,
            heightCm: 180,
            weightKg: 82,
            goalWeightKg: 77,
            weeklyLbChangeTarget: -1.0,
            usesImperialUnits: true,
            activity: .moderate,
            goalType: .lose,
            dietStyle: .balanced
        )
        ctx.insert(settings)
        let goal = DailyGoal(date: Date(), calories: 2200, proteinG: 180, carbsG: 210, fatG: 65)
        ctx.insert(goal)
        let cal = Calendar.current
        let yesterday = cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        ctx.insert(Meal(name: "Greek Yogurt Bowl", calories: 340, proteinG: 28, carbsG: 36, fatG: 8, loggedAt: yesterday, isEstimate: false))
        ctx.insert(Meal(name: "Turkey Sandwich", calories: 480, proteinG: 34, carbsG: 44, fatG: 16, loggedAt: yesterday, isEstimate: false))
        ctx.insert(Meal(name: "2 Eggs", calories: 144, proteinG: 12, carbsG: 1, fatG: 10, loggedAt: Date(), isEstimate: false))
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestingEditMeal") {
            // The Trubar barcode log from Luke's screenshot, brand repeated in the stored name.
            var noon = cal.dateComponents([.year, .month, .day], from: Date())
            noon.hour = 11
            noon.minute = 42
            ctx.insert(Meal(
                name: "Trubar Protein Bar, Oh Oh Cookie Dough",
                calories: 95, proteinG: 6, carbsG: 12, fatG: 4,
                loggedAt: cal.date(from: noon) ?? Date(),
                isEstimate: false,
                barcode: "0859146006175",
                quantity: 1,
                unit: "bar",
                brand: "Trubar",
                nutritionSource: MacroTrackingEngine.NutritionSource.manufacturer.rawValue,
                nutritionConfidence: MacroTrackingEngine.NutritionConfidence.high.rawValue
            ))
        }
        #endif
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-UITesting") && (args.contains("-UITestingTodayDesign") || args.contains("-UITestingTodayOver")) {
            settings.weightKg = GoalWeightMath.kilograms(fromLb: 180)
            settings.startingWeightKg = settings.weightKg
            settings.goalWeightKg = args.contains("-UITestingTodayNoGoal") ? nil : GoalWeightMath.kilograms(fromLb: 170)
            if args.contains("-UITestingTodayOver") {
                ctx.insert(Meal(name: "Large Dinner", calories: 2976, proteinG: 178, carbsG: 260, fatG: 98, loggedAt: Date(), isEstimate: false, nutritionSource: MacroTrackingEngine.NutritionSource.userProvided.rawValue))
            } else {
                for meal in (try? ctx.fetch(FetchDescriptor<Meal>())) ?? [] where Calendar.current.isDateInToday(meal.loggedAt) {
                    ctx.delete(meal)
                }
                ctx.insert(Meal(name: "Crunchy Roasted Edamame", calories: 120, proteinG: 14, carbsG: 8, fatG: 5, loggedAt: Date(), isEstimate: false, nutritionSource: MacroTrackingEngine.NutritionSource.userProvided.rawValue))
            }
            UserDefaults.standard.set(GoalPopupGate.dayKey(Date()), forKey: "goalPopupLastShownDay")
        }
        #if DEBUG
        if args.contains("-UITesting") && args.contains("-UITestingCaloriesFloor") {
            settings.sex = .female
            settings.age = 60
            settings.heightCm = 150
            settings.weightKg = GoalWeightMath.kilograms(fromLb: 120)
            settings.goalWeightKg = GoalWeightMath.kilograms(fromLb: 100)
            settings.weeklyLbChangeTarget = -2.0
            settings.activity = .sedentary
            settings.goalType = .lose
        }
        #endif
        #endif
        try? ctx.save()
            }
    }
}

final class AppState: ObservableObject {
    @Published var hasCompletedOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: "hasCompletedOnboarding") }
    }
    /// Set after onboarding so the home screen opens Larry voice chat once.
    @Published var openLarryChatOnNextAppear = false
    @Published var isPro: Bool = false
    @Published var scansToday: Int = 0
    /// Fullscreen "Larry Reacts" sequence after a food log.
    @Published var larryReaction: LarryReactionSnapshot?
    /// Skip the Today-screen chip when Larry Reacts is about to play.
    @Published var suppressNextLogCelebration = false
    /// Invite token kept through signup. Cleared after accept, or when the link is dead.
    @Published var pendingChallengeToken: String? = nil {
        didSet { persistPendingChallengeToken() }
    }
    @Published var showChallengeAccept = false
    /// Main tabs switch to Today after a challenge is accepted.
    @Published var focusTodayTab = false
    /// Bumped when the center Larry button should open the mic, even mid-reply.
    @Published var larryListenNonce = 0
    /// Shown on the center button so listening, logging, and speaking look different.
    @Published var voicePhase: VoiceTurnPhase = .idle

    func presentLarryReaction(_ snapshot: LarryReactionSnapshot, afterSheetDismiss: Bool = true) {
        suppressNextLogCelebration = true
        Task { @MainActor in
            self.playFoodClip(for: snapshot)
        }
        guard afterSheetDismiss else {
            larryReaction = snapshot
            return
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            larryReaction = snapshot
        }
    }

    @MainActor
    private func playFoodClip(for snapshot: LarryReactionSnapshot) {
        let name = snapshot.mealName.lowercased()
        let junkWords = ["pizza", "burger", "fries", "donut", "cake", "candy", "cookie", "ice cream", "soda", "chips", "beer", "wine", "twinkie"]
        let junk = junkWords.contains { name.contains($0) }
        let over = snapshot.goal.map { snapshot.newConsumed.calories > $0.calories } ?? false
        if over {
            LarryVoicePlayer.shared.play(trigger: "over_calories")
        } else if junk {
            LarryVoicePlayer.shared.play(trigger: "food_junk")
        } else {
            if LarryQuoteBank.isDecentProtein(calories: snapshot.delta.calories, protein: snapshot.delta.proteinG) {
                // The bundled good-food clips are too enthusiastic. The grudging reaction is shown on screen.
                LarryVoicePlayer.shared.stop()
            } else {
                LarryVoicePlayer.shared.play(trigger: "food_good")
            }
        }
    }

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-resetOnboarding") || args.contains("-UITestingOnboarding") {
            UserDefaults.standard.set(false, forKey: "hasCompletedOnboarding")
        } else if args.contains("-UITestingSeeded") {
            UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        }
        hasCompletedOnboarding = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
        pendingChallengeToken = UserDefaults.standard.string(forKey: Self.pendingChallengeTokenKey)
        resetScansIfNewDay()
    }

    @MainActor
    func registerChallengeLink(_ token: String) {
        let clean = ChallengeLink.normalizeToken(token)
        guard ChallengeLink.isValidToken(clean) else { return }
        pendingChallengeToken = clean
        UserDefaults.standard.removeObject(forKey: Self.dismissedChallengeTokenKey)
        ProductAnalytics.track(.challengeLinkOpened, metadata: [
            "authenticated": SupabaseService.shared.isSignedIn ? "true" : "false",
        ])
        if hasCompletedOnboarding {
            showChallengeAccept = true
        }
    }

    func presentIncomingChallengeIfNeeded() {
        guard hasCompletedOnboarding, hasActionableIncomingChallenge else { return }
        showChallengeAccept = true
    }

    var hasActionableIncomingChallenge: Bool {
        guard let pendingChallengeToken, ChallengeLink.isValidToken(pendingChallengeToken) else { return false }
        return UserDefaults.standard.string(forKey: Self.dismissedChallengeTokenKey) != pendingChallengeToken
    }

    func reopenIncomingChallenge() {
        UserDefaults.standard.removeObject(forKey: Self.dismissedChallengeTokenKey)
        showChallengeAccept = true
    }

    func postponeIncomingChallenge() {
        if let pendingChallengeToken {
            UserDefaults.standard.set(pendingChallengeToken, forKey: Self.dismissedChallengeTokenKey)
        }
        showChallengeAccept = false
    }

    /// Swipe-down on the accept sheet. Keeps the token so Progress can reopen it.
    func noteChallengeSheetDismissed() {
        guard let pendingChallengeToken else { return }
        if UserDefaults.standard.string(forKey: Self.dismissedChallengeTokenKey) == pendingChallengeToken {
            return
        }
        UserDefaults.standard.set(pendingChallengeToken, forKey: Self.dismissedChallengeTokenKey)
    }

    /// Drops the saved link without closing the accept sheet.
    func dropIncomingToken() {
        pendingChallengeToken = nil
        UserDefaults.standard.removeObject(forKey: Self.dismissedChallengeTokenKey)
    }

    func clearIncomingChallenge() {
        dropIncomingToken()
        showChallengeAccept = false
    }

    func completeChallengeHandoff() {
        clearIncomingChallenge()
        focusTodayTab = true
    }

    private static let pendingChallengeTokenKey = "pendingChallengeToken"
    private static let dismissedChallengeTokenKey = "dismissedChallengeToken"

    private func persistPendingChallengeToken() {
        if let pendingChallengeToken {
            UserDefaults.standard.set(pendingChallengeToken, forKey: Self.pendingChallengeTokenKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.pendingChallengeTokenKey)
        }
    }

    func resetScansIfNewDay() {
        let key = "scansDate"
        let today = Calendar.current.startOfDay(for: Date())
        if let saved = UserDefaults.standard.object(forKey: key) as? Date,
           Calendar.current.isDate(saved, inSameDayAs: today) {
            scansToday = UserDefaults.standard.integer(forKey: "scansToday")
        } else {
            scansToday = 0
            UserDefaults.standard.set(today, forKey: key)
            UserDefaults.standard.set(0, forKey: "scansToday")
        }
    }

    func recordScan() {
        scansToday += 1
        UserDefaults.standard.set(scansToday, forKey: "scansToday")
    }

    var isFounders: Bool { AppConfig.isFoundersEdition }

    var canScanFood: Bool {
        isFounders || isPro || scansToday < AppConfig.freeScansPerDay
    }

    var scanAllowanceLabel: String {
        if isFounders { return "Founders · unlimited photos" }
        if isPro { return "Scans today: \(scansToday)/∞" }
        return "Scans today: \(scansToday)/\(AppConfig.freeScansPerDay)"
    }
}
