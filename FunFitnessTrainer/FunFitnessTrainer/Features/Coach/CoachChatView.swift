import SwiftUI
import SwiftData
import UIKit

struct ChatBubble: Identifiable {
    let id: UUID
    let text: String
    let isUser: Bool

    init(id: UUID = UUID(), text: String, isUser: Bool) {
        self.id = id
        self.text = text
        self.isUser = isUser
    }
}

private enum LarryTalkPhase: Equatable {
    case idle
    case listening
    case thinking
    case reply
}

struct CoachChatView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var appState: AppState
    @Query(sort: \Meal.loggedAt, order: .reverse) private var allMeals: [Meal]
    @Query(sort: \ExerciseLog.loggedAt, order: .reverse) private var allExercises: [ExerciseLog]
    @Query private var goals: [DailyGoal]
    @Query private var settingsList: [UserSettings]
    @Query private var phrases: [TrainerPhrase]

    /// When embedded in the tab pill, hide the close control and leave room for the pill.
    var showsCloseButton: Bool = true
    /// False while another tab is showing. The chat stays mounted so a log in flight is not thrown away.
    var isActive: Bool = true
    var onReturnHome: (() -> Void)? = nil
    /// Opens the existing photo log. The message bar owns the only camera button.
    var onCamera: (() -> Void)? = nil

    @StateObject private var voice = VoiceCoachService()
    @ObservedObject private var healthKit = HealthKitService.shared
    @State private var messages: [ChatBubble] = []
    @State private var input = ""
    @State private var isLoading = false
    @State private var thinkingWatchdog: Task<Void, Never>?
    @State private var showRetry = false
    @State private var retryText = ""
    @State private var retryVoiceMode = false
    @State private var sendGeneration = 0
    @State private var showKeyboard = false
    @State private var keyboardOverlap: CGFloat = 0
    @FocusState private var composerFocused: Bool
    @State private var keyboardVisible = false
    @State private var voiceError: String?
    @State private var phase: LarryTalkPhase = .idle
    @State private var larryReply = ""
    @State private var replyEmotion: LarryEmotion = .neutral
    @State private var poseTick = 0
    @State private var displayedConsumed: MacroTotals?
    @State private var dinnerPlates: [TrainerService.DinnerPlate] = []
    @State private var dinnerHeader = ""
    @State private var platesAppeared = false
    /// Other real products when a typed or spoken food was ambiguous.
    @State private var foodChoices: [FoodLookupChoice] = []
    @State private var foodChoicePrompt = ""
    @State private var mealsAwaitingFoodChoice: [Meal] = []
    @State private var optimisticMealIDs: [UUID] = []
    @State private var chipMealIDs: [UUID] = []
    /// Shown immediately from the estimate. The meal query can lag a frame behind the insert.
    @State private var loggedChip: StageLoggedChip?
    /// User message the logged chip belongs to. The chip renders under Larry's reply to it.
    @State private var chipUserMessageID: UUID?
    @State private var skipNextSuggestedMealInsert = false
    /// Lookup that refines the rows this turn logged up front. Larry's confirmation waits for it.
    @State private var optimisticRefineTask: Task<Void, Never>?
    @State private var optimisticLoggedIDs: [UUID] = []
    @State private var optimisticLogGeneration = -1
    /// Turn that the open listen belongs to. A late reply for an older turn must not grab the mic.
    @State private var activeVoiceTurn = 0

    private var todayMeals: [Meal] {
        DaySummaryService.mealsToday(from: allMeals)
    }

    private var consumed: MacroTotals {
        DaySummaryService.totals(for: todayMeals)
    }

    private var todayGoal: DailyGoal? {
        DaySummaryService.goal(for: Date(), goals: goals)
    }

    private var todayExercises: [ExerciseLog] {
        DaySummaryService.exercisesToday(from: allExercises)
    }

    private var exerciseBurned: Double {
        DaySummaryService.activityCalorieBonus(
            manualExerciseCalories: DaySummaryService.exerciseCaloriesBurned(for: todayExercises),
            healthKitActiveEnergy: healthKit.calorieBonusFromHealth,
            useHealthKit: healthKit.isConnected
        )
    }

    private var baseGoalPayload: MacroGoalPayload? {
        DaySummaryService.foodTarget(from: settingsList.first)
    }

    private var goalPayload: MacroGoalPayload? {
        baseGoalPayload
    }

    private var remainingMacros: MacroTotals? {
        guard let goalPayload else { return nil }
        return DaySummaryService.remaining(consumed: consumed, goal: goalPayload)
    }

    private var userWeightKg: Double {
        settingsList.first?.weightKg ?? 75
    }

    private var goalTypeLabel: String {
        settingsList.first?.resolvedGoalType.rawValue ?? "lose"
    }

    private var displayedBubble: String {
        switch phase {
        case .idle:
            return idlePrompt
        case .listening:
            let live = voice.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            return live.isEmpty ? "|" : live + "|"
        case .thinking:
            return "Give me a second..."
        case .reply:
            return larryReply
        }
    }

    private var idlePrompt: String {
        if consumed.calories > 0 {
            return "\(MacroTrackingEngine.displayCalories(consumed.calories)) calories. Don't get comfortable. What else did you eat?"
        }
        return "I'm not here to babysit. What did you eat?"
    }

    private var activePose: LarryVoicePose {
        if voiceError != nil, phase == .idle { return .yell }
        switch phase {
        case .idle:
            return StageLarry.restingPose
        case .listening:
            let cycle = StageLarry.listenCycle
            return cycle[poseTick % cycle.count]
        case .thinking:
            return .scowl
        case .reply:
            let spoken = LarryPoseSelector.pose(
                for: replyEmotion,
                seed: LarryPoseSelector.seed(for: larryReply),
                flavorText: larryReply
            )
            return spoken.isNegative ? spoken : StageLarry.restingPose
        }
    }

    private var isTypingCompact: Bool {
        composerFocused || (keyboardVisible && isActive)
    }

    var body: some View {
        GeometryReader { root in
            let stageHeight = StageLarry.stageHeight(forSafeHeight: root.size.height, compact: isTypingCompact)
            ZStack(alignment: .top) {
                StageTheme.screen.ignoresSafeArea()
                VStack(spacing: 0) {
                    stage
                        .frame(height: stageHeight)
                        .zIndex(1)
                    threadSheet
                }
                .padding(.bottom, keyboardOverlap)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: isTypingCompact)
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                        updateKeyboardOverlap(note, viewBottom: geo.frame(in: .global).maxY)
                    }
                    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                        keyboardVisible = true
                    }
                    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                        keyboardVisible = false
                    }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: isActive) { _, active in
            guard !active, voice.isRecording else { return }
            Task {
                _ = await voice.stopRecording()
                if phase == .listening {
                    phase = .idle
                }
            }
        }
        .onChange(of: appState.larryListenNonce) { _, nonce in
            guard nonce > 0 else { return }
            if voice.phase == .listening {
                finishVoiceAndSend()
            } else {
                beginVoiceInput()
            }
        }
        .onChange(of: voice.phase) { _, newPhase in
            appState.voicePhase = newPhase
            if newPhase == .idle, phase == .listening {
                phase = .idle
                voiceError = voice.lastError
            }
        }
        .task {
            restoreTodayChat()
            await healthKit.bootstrapIfConnected()
            await voice.prepare()
            displayedConsumed = consumed
        }
        .onChange(of: consumed) { _, newValue in
            refreshLoggedChip()
            guard phase != .reply else { return }
            displayedConsumed = newValue
        }
        .onChange(of: showKeyboard) { _, show in
            composerFocused = show
        }
        .onChange(of: dinnerPlates) { _, plates in
            platesAppeared = false
            guard !plates.isEmpty else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.78).delay(0.05)) {
                platesAppeared = true
            }
        }
        .alert("Voice unavailable", isPresented: .init(
            get: { voice.permissionDenied },
            set: { _ in }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Enable Microphone and Speech Recognition for Larry in Settings → \(LarryMcQuade.appName).")
        }
        .sensoryFeedback(.impact(flexibility: .solid, intensity: 0.8), trigger: phase)
    }

    // MARK: Stage

    private var stickerLine: String {
        StageLarry.stickerLine(turn: messages.filter(\.isUser).count)
    }

    private var stage: some View {
        ZStack(alignment: .top) {
            StageBackdrop(compact: isTypingCompact)
                .ignoresSafeArea(edges: .top)
            stageLarry
            topBar
                .padding(.horizontal, 16)
                .padding(.top, 4)
        }
    }

    private var stageLarry: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let compact = isTypingCompact
            let larryH = compact ? 48 : h * 0.95
            let frameTop = compact ? 2 : h - larryH + 18
            // In the compact header, Larry stands between the close button and the calorie count.
            let compactX = (58 + max(100, w / 2 - 78)) / 2
            ZStack {
                Image(activePose.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(height: larryH)
                    .shadow(color: StageTheme.angryRed.opacity(0.6), radius: compact ? 5 : 14)
                    .shadow(color: .black.opacity(0.55), radius: 12, y: 10)
                    .id(activePose)
                    .transition(.opacity)
                    .position(x: compact ? compactX : w / 2, y: frameTop + larryH / 2)
                AngerMark()
                    .stroke(StageTheme.angryRed, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .frame(width: 34, height: 34)
                    .rotationEffect(.degrees(12))
                    .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
                    .position(x: w / 2 + (h * 0.95) * 0.22, y: (h * 0.05 + 18) + (h * 0.95) * 0.13)
                    .opacity(compact ? 0 : 1)
                StageSticker(text: stickerLine)
                    .id(stickerLine)
                    .transition(.scale.combined(with: .opacity))
                    .position(x: w - 96, y: (h * 0.05 + 18) + (h * 0.95) * 0.66)
                    .opacity(compact ? 0 : 1)
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: activePose)
            .animation(.spring(response: 0.4, dampingFraction: 0.6), value: stickerLine)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Thread

    private var threadSheet: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(0.22))
                .frame(width: 44, height: 5)
                .accessibilityElement()
                .accessibilityLabel("Chat sheet")
                .accessibilityIdentifier("larryChatHandle")
                .padding(.top, 9)
                .padding(.bottom, 4)
                .zIndex(2)
            threadScroll
                .frame(minHeight: 0, maxHeight: .infinity)
                .clipped()
            stageControls
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
        }
        .background { StageSheetBackground() }
    }

    /// Index of the latest user message. That turn renders full size; older turns are a touch smaller.
    private var latestTurnStart: Int {
        messages.lastIndex(where: \.isUser) ?? 0
    }

    private var latestLarryID: UUID? {
        guard phase != .thinking, phase != .listening else { return nil }
        guard let last = messages.last, !last.isUser else { return nil }
        return last.id
    }

    /// The Larry reply right after the logging message. Nil while that reply is pending,
    /// so the chip sits at the bottom of the thread under "Give me a second...".
    private var chipAnchorID: UUID? {
        guard let chipUserMessageID, let index = messages.firstIndex(where: { $0.id == chipUserMessageID }) else {
            return messages.last(where: { !$0.isUser })?.id
        }
        return messages[(index + 1)...].first(where: { !$0.isUser })?.id
    }

    private var threadScrollKey: String {
        "\(messages.count)-\(phase)-\(loggedChip?.calories ?? -1)-\(foodChoices.count)-\(dinnerPlates.count)-\(voice.liveTranscript.count)-\(showKeyboard)-\(keyboardOverlap)-\(isTypingCompact)"
    }

    private var threadScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: isTypingCompact ? 6 : 10) {
                    Text("TODAY")
                        .font(.system(size: 12.5, weight: .heavy))
                        .kerning(1)
                        .foregroundStyle(.white.opacity(0.5))
                        .padding(.top, 2)
                        .padding(.bottom, 2)

                    if messages.isEmpty, phase == .idle || phase == .reply {
                        larryBubble(idlePrompt, latest: true, compact: false)
                    }

                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, bubble in
                        let compact = index < latestTurnStart
                        if bubble.isUser {
                            userBubble(bubble.text, compact: compact)
                        } else {
                            larryBubble(bubble.text, latest: bubble.id == latestLarryID, compact: compact)
                        }
                        if let loggedChip, bubble.id == chipAnchorID {
                            loggedMealChip(loggedChip)
                                .padding(.top, 2)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }

                    if phase == .listening {
                        let live = voice.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
                        userBubble(live.isEmpty ? "Listening..." : live, compact: false, live: true)
                    }
                    if phase == .thinking {
                        larryBubble("Give me a second...", latest: true, compact: false)
                    }
                    if showRetry {
                        retryButton
                    }
                    if let loggedChip, chipAnchorID == nil {
                        loggedMealChip(loggedChip)
                            .padding(.top, 2)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if phase == .reply, !dinnerPlates.isEmpty {
                        dinnerOptionsPanel
                    }
                    if !foodChoices.isEmpty {
                        foodChoicePanel
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("threadBottom")
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("larryThread")
            .background {
                GeometryReader { viewport in
                    Color.clear
                        .onChange(of: viewport.size.height) { _, _ in
                            guard isTypingCompact else { return }
                            proxy.scrollTo("threadBottom", anchor: .bottom)
                            DispatchQueue.main.async {
                                proxy.scrollTo("threadBottom", anchor: .bottom)
                            }
                        }
                }
            }
            .clipped()
            .mask(
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: isTypingCompact ? 10 : 14)
                    Color.black
                }
            )
            .onAppear {
                proxy.scrollTo("threadBottom", anchor: .bottom)
            }
            .onChange(of: threadScrollKey) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo("threadBottom", anchor: .bottom)
                }
                // Bubbles and the keyboard settle a beat later. Land on the newest message once they have.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("threadBottom", anchor: .bottom)
                    }
                }
            }
        }
    }

    private func userBubble(_ text: String, compact: Bool, live: Bool = false) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 7, topTrailingRadius: 22, style: .continuous)
        return Text(text)
            .font(.system(size: compact ? 15.5 : 17, weight: .bold))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, compact ? 14 : 16)
            .padding(.vertical, compact ? 8 : 11)
            .background(StageTheme.userBubble.opacity(live ? 0.55 : 1), in: shape)
            .overlay {
                if live {
                    shape.stroke(Color.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            .frame(maxWidth: 300, alignment: .trailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .opacity(compact ? 0.86 : 1)
            .accessibilityLabel("You: \(text)")
    }

    private func larryBubble(_ text: String, latest: Bool, compact: Bool) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 7, bottomTrailingRadius: 22, topTrailingRadius: 22, style: .continuous)
        return Text(text)
            .font(.system(size: compact ? 15.5 : 17, weight: .bold))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, compact ? 14 : 16)
            .padding(.vertical, compact ? 8 : 12)
            .background(latest ? StageTheme.larryLatest : StageTheme.larryBubble, in: shape)
            .overlay(shape.stroke(latest ? StageTheme.pinkBorder.opacity(0.6) : Color.white.opacity(0.14), lineWidth: latest ? 1.5 : 1))
            .background(shape.stroke(StageTheme.hotPink.opacity(latest ? 0.16 : 0), lineWidth: 7))
            .overlay(alignment: .topLeading) {
                if latest {
                    BubbleTail()
                        .fill(StageTheme.larryLatest)
                        .frame(width: 30, height: 17)
                        .offset(x: 120, y: -15.5)
                }
            }
            .frame(maxWidth: 312, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, latest ? 12 : 0)
            .opacity(compact ? 0.86 : 1)
            .accessibilityLabel("Larry: \(text)")
    }

    private var topBar: some View {
        ZStack {
            if let payload = goalPayload {
                let shown = displayedConsumed ?? consumed
                Text(StageLogCopy.calorieProgress(eaten: shown.calories, goal: payload.calories))
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.7), radius: 6, y: 2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            HStack {
                Button(action: returnHome) {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(Color(red: 18 / 255, green: 12 / 255, blue: 30 / 255).opacity(0.8), in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                }
                .accessibilityLabel("Close")
                Spacer()
                if todayGoal == nil, let payload = baseGoalPayload {
                    Button("Use plan") { applyGoal(payload) }
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(StageTheme.orbStart.opacity(0.45), in: Capsule())
                        .overlay(Capsule().stroke(StageTheme.sheetEdge.opacity(0.7), lineWidth: 1))
                }
            }
        }
    }

    private var dinnerOptionsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(dinnerHeader.isEmpty ? "Pick one" : dinnerHeader)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)

            VStack(spacing: 8) {
                ForEach(Array(dinnerPlates.enumerated()), id: \.element.id) { index, plate in
                    dinnerPlateCard(plate)
                        .opacity(platesAppeared ? 1 : 0)
                        .offset(y: platesAppeared ? 0 : 14)
                        .animation(
                            .spring(response: 0.38, dampingFraction: 0.78)
                                .delay(Double(index) * 0.055),
                            value: platesAppeared
                        )
                }
            }
        }
    }

    private func dinnerPlateCard(_ plate: TrainerService.DinnerPlate) -> some View {
        Button {
            HomeHaptics.soft()
            pickDinnerPlate(plate)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(plate.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(BrandTheme.homePrimaryText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(plate.calories) cal")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                        Text("\(plate.protein)g protein")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                        Text("\(plate.carbs)g C · \(plate.fat)g F")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(BrandTheme.homeTertiaryText)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 4)

                VStack(spacing: 2) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(BrandTheme.purple)
                    Text("Log this")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(BrandTheme.homeSecondaryText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(BrandTheme.homeCardSolid.opacity(0.92))
                    .shadow(color: BrandTheme.purple.opacity(0.18), radius: 14, y: 6)
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 0.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plate.name), \(plate.calories) calories, \(plate.protein) grams protein. Log this.")
    }

    private var foodChoicePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(foodChoicePrompt.isEmpty ? "Not that one?" : foodChoicePrompt)
                .font(.caption.weight(.semibold))
                .foregroundStyle(BrandTheme.homeSecondaryText)
            ForEach(foodChoices) { choice in
                Button {
                    HomeHaptics.soft()
                    pickFoodChoice(choice)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(choice.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(BrandTheme.homePrimaryText)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(choice.detail)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        Spacer(minLength: 4)
                        Text("Log this")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(BrandTheme.homeSecondaryText)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(BrandTheme.homeCardSolid.opacity(0.92))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.06), lineWidth: 0.5)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(choice.title). \(choice.detail). Log this.")
            }
        }
    }

    private func rememberChip(ids: [UUID], name: String, calories: Double, proteinG: Double) {
        guard !ids.isEmpty else { return }
        if Set(ids).isDisjoint(with: chipMealIDs) {
            chipUserMessageID = messages.last(where: \.isUser)?.id
        }
        chipMealIDs = ids
        loggedChip = StageLoggedChip(mealIDs: ids, name: name, calories: calories, proteinG: proteinG)
    }

    /// Sums every row from this log. A partial query must not replace the plate with one burger.
    private func refreshLoggedChip() {
        guard !chipMealIDs.isEmpty else { return }
        let meals = chipMealIDs.compactMap { id in allMeals.first { $0.id == id } }
        guard StageChipMath.includesEveryRow(found: meals.count, expected: chipMealIDs.count) else { return }
        let summed = StageChipMath.aggregate(
            names: meals.map(\.name),
            calories: meals.map(\.calories),
            protein: meals.map(\.proteinG)
        )
        loggedChip = StageLoggedChip(
            mealIDs: chipMealIDs,
            name: summed.name,
            calories: summed.calories,
            proteinG: summed.protein
        )
    }

    private func loggedMealChip(_ chip: StageLoggedChip) -> some View {
        HStack(spacing: 11) {
            FoodSymbolIcon(name: chip.name, size: 21)
                .frame(width: isTypingCompact ? 34 : 44, height: isTypingCompact ? 34 : 44)
                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(chip.name)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(StageLogCopy.chipDetail(calories: chip.calories, protein: chip.proteinG))
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                loggedBadge
                Button("Undo", action: undoLoggedChip)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .buttonStyle(.plain)
                    .accessibilityLabel("Undo")
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 14)
        .padding(.vertical, isTypingCompact ? 6 : 9)
        .background(StageTheme.chipFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(StageTheme.chipBorder.opacity(0.55), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 11, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("larryLoggedCard")
    }

    private var loggedBadge: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .black))
                .foregroundStyle(Color(red: 4 / 255, green: 42 / 255, blue: 48 / 255))
                .frame(width: 19, height: 19)
                .background(StageTheme.checkCyan, in: Circle())
            Text("Logged")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(StageTheme.loggedCyan)
        }
    }

    private var quickAddFoods: [QuickAddFood] {
        let now = Date()
        let cutoff = Calendar.current.date(byAdding: .day, value: -(QuickAddPicker.lookbackDays + 1), to: now) ?? now
        let recent = allMeals.prefix(while: { $0.loggedAt >= cutoff }).map(QuickAddSource.init(meal:))
        return QuickAddPicker.pick(from: Array(recent), now: now)
    }

    private var logAgainLimit: Int {
        LogAgainCopy.cardLimit(forScreenHeight: UIScreen.main.bounds.height)
    }

    /// Photo, product image, and brand from the most recent log of this food, if any.
    private func logAgainArt(_ food: QuickAddFood) -> LogAgainArt {
        guard let meal = allMeals.first(where: { QuickAddPicker.key(for: $0.name) == food.key }) else {
            return LogAgainArt()
        }
        return LogAgainArt(
            photoData: meal.photoData,
            imageURL: meal.productImageURL.flatMap(URL.init(string:)),
            brand: meal.brand
        )
    }

    private var stageControls: some View {
        VStack(spacing: isTypingCompact ? 4 : 10) {
            if let voiceError {
                Text(voiceError)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
            }
            if voice.isRecording {
                Text("Listening. Tap to send.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
            } else if showKeyboard {
                messageField
                    .padding(.horizontal, 16)
            } else {
                let foods = Array(quickAddFoods.prefix(logAgainLimit))
                if !foods.isEmpty {
                    LogAgainList(foods: foods, art: logAgainArt, onAdd: quickAdd)
                }
            }
            ThumbControlDock(
                showKeyboard: showKeyboard,
                cameraDisabled: onCamera == nil,
                onCamera: { onCamera?() },
                onKeyboard: { showKeyboard.toggle() }
            ) {
                micOrb
            }
        }
        .padding(.top, isTypingCompact ? 4 : 8)
        .padding(.bottom, 2)
    }

    private var canSendTypedMessage: Bool {
        !isLoading && phase != .thinking && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var messageField: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message Larry", text: $input, axis: .vertical)
                .focused($composerFocused)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .tint(StageTheme.orbStart)
                .lineLimit(1...4)
                .submitLabel(.send)
                .onSubmit { sendUser(input, voiceMode: false) }
                .accessibilityIdentifier("larryMessageField")

            Button {
                sendUser(input, voiceMode: false)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(canSendTypedMessage ? StageTheme.orbStart : Color.white.opacity(0.28))
            }
            .buttonStyle(.plain)
            .disabled(!canSendTypedMessage)
            .accessibilityLabel("Send message")
            .accessibilityIdentifier("larrySendButton")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(StageTheme.controlFill.opacity(0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private var micOrb: some View {
        Button(action: micTapped) {
            ZStack {
                if voice.isRecording {
                    PulseRing()
                        .frame(width: 76, height: 76)
                }
                Circle()
                    .fill(LinearGradient(colors: [StageTheme.orbStart, StageTheme.orbEnd], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 64, height: 64)
                    .shadow(color: StageTheme.orbStart.opacity(0.6), radius: 12, y: 6)
                Image(systemName: voice.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 76, height: 68)
            .scaleEffect(isTypingCompact ? 0.8 : 1)
            .frame(width: 76, height: isTypingCompact ? 54 : 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(voice.permissionDenied)
        .accessibilityLabel(voice.isRecording ? "Stop and send" : "Talk to Larry")
    }

    /// One tap re-log of a recent meal. Same macros, no parser, canned Larry line.
    private func quickAdd(_ food: QuickAddFood) {
        dinnerPlates = []
        foodChoices = []
        foodChoicePrompt = ""
        messages.append(ChatBubble(text: food.name, isUser: true))
        let meal = QuickAddPicker.makeMeal(from: food)
        context.insert(meal)
        try? context.save()
        displayedConsumed = nil
        rememberChip(ids: [meal.id], name: meal.name, calories: meal.calories, proteinG: meal.proteinG)
        let line = QuickAddPicker.reaction(turn: messages.filter(\.isUser).count)
        messages.append(ChatBubble(text: line, isUser: false))
        persistChat()
        replyEmotion = .neutral
        HomeHaptics.success()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
            larryReply = line
            phase = .reply
        }
    }

    /// The tab shell ignores the keyboard, so lift the composer by the covered distance.
    private func updateKeyboardOverlap(_ note: Notification, viewBottom: CGFloat) {
        guard !showsCloseButton else { return }
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let overlap = max(0, viewBottom - frame.minY)
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        withAnimation(.easeOut(duration: duration)) {
            keyboardOverlap = overlap
        }
    }

    private func micTapped() {
        voiceError = nil
        if voice.phase == .listening || voice.isRecording {
            finishVoiceAndSend()
        } else {
            beginVoiceInput()
        }
    }

    /// Mic and the center Larry button share this. It interrupts a reply and does not wait on the previous lookup.
    private func beginVoiceInput() {
        LarryReplySpeaker.shared.stop()
        LarryVoicePlayer.shared.stop()

        dinnerPlates = []
        showKeyboard = false
        composerFocused = false
        Task {
            if !voice.isReady {
                await voice.prepare()
            }
            do {
                let turn = try voice.startRecording()
                activeVoiceTurn = turn
                voiceError = nil
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    phase = .listening
                }
                Task {
                    try? await Task.sleep(nanoseconds: 45_000_000_000)
                    voice.timeoutIfStill(turn)
                }
            } catch {
                phase = .idle
                voiceError = error.localizedDescription
            }
        }
    }

    private func finishVoiceAndSend() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            phase = .thinking
        }
        startThinkingWatchdog()
        Task {
            let transcript = await voice.stopRecording()
            guard !transcript.isEmpty else {
                phase = .idle
                voice.finishSpeaking()
                voiceError = "Didn't catch that. Try again."
                return
            }
            sendUser(transcript, voiceMode: true, continuingVoiceTurn: true)
        }
    }

    private func restoreTodayChat() {
        let stored = CoachChatPersistence.loadBubbles()
        guard !stored.isEmpty else { return }
        messages = stored.map {
            ChatBubble(id: $0.id, text: $0.text, isUser: $0.isUser)
        }
    }

    private func persistChat() {
        let stored = messages.map {
            CoachChatPersistence.StoredBubble(
                id: $0.id,
                text: $0.text,
                isUser: $0.isUser,
                createdAt: Date()
            )
        }
        CoachChatPersistence.save(stored)
    }


    private var retryButton: some View {
        Button {
            let text = retryText
            let voice = retryVoiceMode
            showRetry = false
            guard !text.isEmpty else { return }
            sendUser(text, voiceMode: voice)
        } label: {
            Text("Retry")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(BrandTheme.purple.opacity(0.9), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Retry")
        .accessibilityIdentifier("larryRetryButton")
    }

    private func startThinkingWatchdog() {
        thinkingWatchdog?.cancel()
        thinkingWatchdog = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 24_000_000_000)
            guard !Task.isCancelled, phase == .thinking else { return }
            presentThinkingFallback()
        }
    }

    private func cancelThinkingWatchdog() {
        thinkingWatchdog?.cancel()
        thinkingWatchdog = nil
    }

    private func presentThinkingFallback() {
        sendGeneration += 1
        isLoading = false
        let line = LarryThinkingFallback.line
        messages.append(ChatBubble(text: line, isUser: false))
        larryReply = line
        showRetry = !retryText.isEmpty
        withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
            phase = .reply
        }
        persistChat()
    }

    private func sendUser(_ text: String, voiceMode: Bool, continuingVoiceTurn: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LarrySendGate.canAccept(
            text: trimmed,
            isLoading: isLoading,
            isThinking: phase == .thinking,
            continuingVoiceTurn: continuingVoiceTurn
        ) else { return }
        sendGeneration += 1
        let turnGeneration = sendGeneration
        isLoading = true
        input = ""
        foodChoices = []
        foodChoicePrompt = ""
        mealsAwaitingFoodChoice = []
        messages.append(ChatBubble(text: trimmed, isUser: true))
        persistChat()
        if TrainerService.commitsFoodLog(trimmed) {
            let estimate = FoodAnalysisService.estimateOffline(from: trimmed)
            let entries = estimate.entriesForLogging()
            // Never log a 0 calorie estimate for a phrase that does not name food.
            let ids = SavedLogConfirmation.isZeroCalorieNonFood(
                utterance: trimmed,
                calories: entries.isEmpty ? estimate.calories : entries.reduce(0) { $0 + $1.calories },
                names: entries.map(\.name)
            ) ? [] : MealLogging.insertReturningMeals(estimate, into: context, estimating: true).map(\.id)
            if !ids.isEmpty {
                optimisticMealIDs = ids
                optimisticLoggedIDs = ids
                optimisticLogGeneration = turnGeneration
                skipNextSuggestedMealInsert = true
                let name = entries.count == 1 ? entries[0].name : entries.map(\.name).joined(separator: ", ")
                let calories = entries.reduce(0) { $0 + $1.calories }
                let protein = entries.reduce(0) { $0 + $1.proteinG }
                rememberChip(
                    ids: ids,
                    name: name.isEmpty ? estimate.name : name,
                    calories: calories > 0 ? calories : estimate.calories,
                    proteinG: protein > 0 ? protein : estimate.proteinG
                )
                HomeHaptics.success()
                let utterance = trimmed
                optimisticRefineTask = Task { @MainActor in
                    let meal = await FoodAnalysisService.resolveSavedMeal(from: utterance)
                    let before = Set(((try? context.fetch(FetchDescriptor<Meal>())) ?? []).map(\.id))
                    MealLogging.refine(ids: ids, with: meal, in: context)
                    guard sendGeneration == turnGeneration else { return }
                    let after = (try? context.fetch(FetchDescriptor<Meal>())) ?? []
                    let created = after.map(\.id).filter { !before.contains($0) }
                    let relatedIDs = ids + created
                    let related = after.filter { relatedIDs.contains($0.id) }
                    let summed = StageChipMath.aggregate(
                        names: related.map(\.name),
                        calories: related.map(\.calories),
                        protein: related.map(\.proteinG)
                    )
                    rememberChip(
                        ids: relatedIDs,
                        name: summed.name,
                        calories: summed.calories,
                        proteinG: summed.protein
                    )
                    optimisticLoggedIDs = relatedIDs
                    rewriteLogConfirmation(ids: relatedIDs, generation: turnGeneration)
                }
            }
        }
        showRetry = false
        retryText = trimmed
        retryVoiceMode = voiceMode
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            phase = .thinking
        }
        startThinkingWatchdog()
        Task { await reply(voiceMode: voiceMode) }
    }

    private func reply(voiceMode: Bool) async {
        let voiceTurn = activeVoiceTurn
        isLoading = true
        defer { isLoading = false }

        let lastUser = messages.last(where: { $0.isUser })?.text ?? ""
        // Intercept dinner asks in the UI so cards show even if the backend path fails.
        if TrainerService.isOpenMealAsk(lastUser) {
            let goal = goalPayload ?? MacroGoalPayload(calories: 2000, proteinG: 150, carbsG: 180, fatG: 60)
            let left = remainingMacros ?? MacroTotals(calories: 800, proteinG: 50, carbsG: 70, fatG: 25)
            let pack = TrainerService.mealSuggestionPack(remaining: left, goal: goal, utterance: lastUser)
            presentDinnerSuggestions(pack, lineID: nil, voiceMode: voiceMode)
            persistChat()
            markCoachSeenToday()
            return
        }

        let dtos = messages.map { ChatMessageDTO(role: $0.isUser ? "user" : "assistant", content: $0.text) }
        let settings = settingsList.first

        let turnGeneration = sendGeneration
        let response = await TrainerService.chatSafely(
            mode: voiceMode ? "voice" : "chat",
            messages: dtos,
            trainerVoice: resolvedVoice(settings),
            phrases: phrases.map(\.text),
            goal: goalPayload,
            consumed: consumed,
            remaining: remainingMacros,
            goalType: goalTypeLabel,
            exerciseCaloriesBurned: exerciseBurned,
            weightKg: userWeightKg,
            stepsToday: healthKit.isConnected ? healthKit.stepsToday : nil,
            stepGoal: HealthActivityPreferences.stepGoal,
            settings: settings
        )
        guard sendGeneration == turnGeneration else { return }
        if let card = response.card, card.type == "menu", !card.items.isEmpty {
            let plates = card.items.map {
                TrainerService.DinnerPlate(name: $0.name, calories: $0.cal, protein: $0.protein, carbs: 0, fat: 0)
            }
            presentDinnerSuggestions(TrainerService.MealSuggestionPack(
                header: card.title ?? "Larry's menu",
                spoken: response.spokenReply,
                plates: plates,
                slot: TrainerService.mealSlot(for: lastUser)
            ), lineID: response.line_id, voiceMode: voiceMode)
        } else {
            var shown = response
            if optimisticLogGeneration == turnGeneration, !optimisticLoggedIDs.isEmpty {
                await optimisticRefineTask?.value
                guard sendGeneration == turnGeneration else { return }
                if let text = savedLogConfirmation(ids: optimisticLoggedIDs) {
                    shown = response.replacingReply(text)
                }
            }
            presentLarry(shown, isMealLog: shown.suggested_meal != nil || optimisticLogGeneration == turnGeneration, fromVoice: voiceMode, turn: voiceTurn)
        }
        persistChat()
        if response.clear_todays_log == true {
            clearTodaysLog()
        } else {
            if !applyQuantityCorrectionFromLatestUserMessage() {
                applySuggestedMeal(response.suggested_meal)
            }
            applySuggestedExercise(response.suggested_exercise)
        }
        // Ignore response.suggested_goal — daily targets come from GoalCalculator only.
        markCoachSeenToday()
    }

    private func presentDinnerSuggestions(_ pack: TrainerService.MealSuggestionPack, lineID: String?, voiceMode: Bool = false) {
        cancelThinkingWatchdog()
        showRetry = false
        if voiceMode {
            // Voice chat says the pack header, which carries the calories and protein left, in Larry's Inferno voice.
            let header = pack.header.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = header.isEmpty ? pack.spoken : header
            messages.append(ChatBubble(text: text, isUser: false))
            LarryVoicePlayer.shared.stop()
            LarryReplySpeaker.shared.speak(text)
        } else {
            let clip = LarryVoicePlayer.shared.playMenu(for: pack.header, lineID: lineID ?? LarryClipSelector.menuTriggerID(for: pack.header))
            messages.append(ChatBubble(text: clip?.text ?? pack.spoken, isUser: false))
        }
        replyEmotion = .neutral
        platesAppeared = false
        withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
            dinnerPlates = pack.plates
            dinnerHeader = pack.header
            larryReply = pack.header
            phase = .reply
        }
    }

    private func pickDinnerPlate(_ plate: TrainerService.DinnerPlate) {
        dinnerPlates = []
        dinnerHeader = ""
        sendUser("I'm having \(plate.name)", voiceMode: false)
    }

    private func playClip(for response: TrainerChatResponse, isMealLog: Bool) {
        if response.line_id != nil, !isMealLog {
            LarryVoicePlayer.shared.playResolved(lineID: response.line_id, trigger: "catchphrase")
            return
        }
        guard !isMealLog else { return }
        let seed = response.reply.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        if seed % 7 == 0 {
            LarryVoicePlayer.shared.playResolved(lineID: "catch_sensei_escalate", trigger: "catchphrase")
        } else if seed % 5 == 0 {
            LarryVoicePlayer.shared.play(trigger: "catchphrase")
        }
    }

    private func presentLarry(_ response: TrainerChatResponse, isMealLog: Bool = false, fromVoice: Bool = false, turn: Int = 0) {
        let lastUser = messages.last(where: { $0.isUser })?.text ?? ""
        let left = remainingMacros
        let spoken = LarryAnswerGuard.rescuedReply(
            reply: response.spokenReply,
            user: lastUser,
            caloriesLeft: left.map { Int($0.calories.rounded()) },
            proteinLeft: left.map { Int($0.proteinG.rounded()) }
        )
        guard !spoken.isEmpty else {
            cancelThinkingWatchdog()
            if phase != .listening {
                phase = .idle
            }
            return
        }
        cancelThinkingWatchdog()
        showRetry = false
        messages.append(ChatBubble(text: spoken, isUser: false))
        if LarryReplyAudioPlan.speaksModelReply(fromVoice: fromVoice) {
            // Hear the answer. A catchphrase clip may follow, never replace it.
            LarryVoicePlayer.shared.stop()
            LarryReplySpeaker.shared.speak(spoken) {
                playClip(for: response, isMealLog: isMealLog)
            }
        } else {
            playClip(for: response, isMealLog: isMealLog)
        }
        if fromVoice, !voice.claimSpeaking(for: turn) {
            persistChat()
            return
        }
        // #region agent log
        AgentDebugLog.emit(
            hypothesisId: "C",
            location: "CoachChatView.presentLarry",
            message: "spoken reply before any nutrition lookup",
            data: [
                "spoken": String(spoken.prefix(240)),
                "isMealLog": isMealLog,
            ]
        )
        // #endregion
        dinnerPlates = []
        dinnerHeader = ""
        replyEmotion = LarryEmotion.fromReply(spoken)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
            larryReply = spoken
            phase = .reply
        }
    }

    /// Confirmation text built from the rows saved for this log, in the order they were logged.
    private func savedLogConfirmation(ids: [UUID]) -> String? {
        let all = (try? context.fetch(FetchDescriptor<Meal>())) ?? []
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = ids.compactMap { byID[$0] }.map {
            SavedLogConfirmation.Row(
                name: $0.name,
                calories: $0.calories,
                proteinG: $0.proteinG,
                carbsG: $0.carbsG,
                fatG: $0.fatG
            )
        }
        return SavedLogConfirmation.reply(for: rows)
    }

    /// If the lookup finishes after Larry's reply is on screen, update that bubble to match the saved rows.
    private func rewriteLogConfirmation(ids: [UUID], generation: Int) {
        guard generation == sendGeneration, optimisticLogGeneration == generation else { return }
        guard let userIndex = messages.lastIndex(where: { $0.isUser }),
              userIndex + 1 < messages.count,
              !messages[userIndex + 1].isUser,
              let text = savedLogConfirmation(ids: ids) else { return }
        let old = messages[userIndex + 1]
        guard old.text != text else { return }
        messages[userIndex + 1] = ChatBubble(id: old.id, text: text, isUser: false)
        if larryReply == old.text { larryReply = text }
        persistChat()
    }

    private func undoLoggedChip() {
        let ids = Set(chipMealIDs)
        let meals = ((try? context.fetch(FetchDescriptor<Meal>())) ?? []).filter { ids.contains($0.id) }
        for meal in meals {
            context.delete(meal)
        }
        try? context.save()
        chipMealIDs = []
        optimisticMealIDs = []
        loggedChip = nil
        chipUserMessageID = nil
        HomeHaptics.soft()
    }

    private func returnHome() {
        if let onReturnHome {
            onReturnHome()
        } else {
            dismiss()
        }
    }

    private func clearTodaysLog() {
        loggedChip = nil
        chipMealIDs = []
        for meal in todayMeals {
            context.delete(meal)
        }
        for exercise in todayExercises {
            context.delete(exercise)
        }
        try? context.save()
    }

    private func applySuggestedMeal(_ payload: MealPayload?) {
        if applyQuantityCorrectionFromLatestUserMessage() { return }
        let alreadyOnToday = skipNextSuggestedMealInsert
        skipNextSuggestedMealInsert = false
        guard let rawPayload = payload, let payload = FoodLogIntent.mealIfLoggable(rawPayload) else { return }
        let inserted = alreadyOnToday
            ? []
            : MealLogging.insertReturningMeals(payload, into: context)
        if !inserted.isEmpty {
            rememberChip(
                ids: inserted.map(\.id),
                name: payload.name,
                calories: payload.calories,
                proteinG: payload.proteinG
            )
        }
        guard !alreadyOnToday, !inserted.isEmpty else { return }

        let source = latestFoodLogDescription() ?? payload.name
        Task {
            let meal = await FoodAnalysisService.resolveSavedMeal(from: source)
            // #region agent log
            AgentDebugLog.emit(
                hypothesisId: "C",
                location: "CoachChatView.applySuggestedMeal",
                message: "saved model estimate",
                data: [
                    "source": source,
                    "calories": meal.calories,
                    "protein": meal.proteinG,
                ]
            )
            // #endregion
            await MainActor.run {
                let saved = MealLogging.replace(meals: inserted, with: meal, in: context)
                if !saved.isEmpty {
                    rememberChip(
                        ids: saved.map(\.id),
                        name: meal.name,
                        calories: meal.calories,
                        proteinG: meal.proteinG
                    )
                }
            }
        }
    }

    private func pickFoodChoice(_ choice: FoodLookupChoice) {
        if !optimisticMealIDs.isEmpty {
            let background = ModelContext(PersistenceController.shared.container)
            // The user picked a different product, so its name replaces the logged one.
            MealLogging.refine(ids: optimisticMealIDs, with: choice.meal, in: background, keepLoggedNames: false)
            optimisticMealIDs = []
        } else if mealsAwaitingFoodChoice.isEmpty {
            let saved = MealLogging.insertReturningMeals(choice.meal, into: context)
            rememberChip(ids: saved.map(\.id), name: choice.meal.name, calories: choice.meal.calories, proteinG: choice.meal.proteinG)
        } else {
            let saved = MealLogging.replace(meals: mealsAwaitingFoodChoice, with: choice.meal, in: context)
            rememberChip(ids: saved.map(\.id), name: choice.meal.name, calories: choice.meal.calories, proteinG: choice.meal.proteinG)
        }
        foodChoices = []
        foodChoicePrompt = ""
        mealsAwaitingFoodChoice = []
    }

    @discardableResult
    private func applyQuantityCorrectionFromLatestUserMessage() -> Bool {
        guard let utterance = messages.last(where: { $0.isUser })?.text,
              let match = FoodLogCorrection.match(utterance: utterance, todayMeals: todayMeals) else {
            return false
        }
        if FoodLogCorrection.isCalorieStatement(utterance),
           let calories = MacroTrackingEngine.parseUserMacros(from: utterance).calories {
            match.meal.calories = calories
            match.meal.nutritionSource = MacroTrackingEngine.NutritionSource.userProvided.rawValue
            match.meal.isEstimate = false
            try? context.save()
            rememberChip(
                ids: [match.meal.id],
                name: match.meal.name,
                calories: match.meal.calories,
                proteinG: match.meal.proteinG
            )
            return true
        }
        let replacement = FoodAnalysisService.estimateOffline(from: match.replacementDescription)
        MealLogging.update(match.meal, with: replacement, in: context)
        return true
    }

    private func latestFoodLogDescription() -> String? {
        for bubble in messages.reversed() where bubble.isUser {
            let trimmed = bubble.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let lower = trimmed.lowercased()
            if lower.contains("log it") || lower.contains("log that") || lower.contains("make sure you log") {
                continue
            }
            if let mention = FoodItemNaming.foodMentionForLogging(from: trimmed) {
                return mention
            }
        }
        return nil
    }

    private func applySuggestedExercise(_ payload: ExercisePayload?) {
        guard let payload else { return }
        ExerciseLogging.insert(payload, into: context)
    }

    private func resolvedVoice(_ settings: UserSettings?) -> String {
        let voice = settings?.trainerVoice ?? ""
        return voice.isEmpty ? LarryMcQuade.defaultVoice : voice
    }

    private func applyGoal(_ payload: MacroGoalPayload) {
        let macros = DaySummaryService.foodTarget(from: settingsList.first) ?? payload
        let start = DaySummaryService.startOfDay()
        if let existing = goals.first(where: { Calendar.current.isDate($0.date, inSameDayAs: start) }) {
            existing.calories = macros.calories
            existing.proteinG = macros.proteinG
            existing.carbsG = macros.carbsG
            existing.fatG = macros.fatG
        } else {
            context.insert(DailyGoal(
                date: Date(),
                calories: macros.calories,
                proteinG: macros.proteinG,
                carbsG: macros.carbsG,
                fatG: macros.fatG
            ))
        }
        markCoachSeenToday()
        try? context.save()
        presentLarry(TrainerChatResponse(
            reply: "Targets locked in, baby. About \(Int(macros.calories)) calories and \(Int(macros.proteinG)) grams of protein today. Discipline tastes better than regret!",
            replies: nil,
            suggested_goal: macros,
            suggested_meal: nil
        ))
        persistChat()
    }

    private func markCoachSeenToday() {
        if let settings = settingsList.first {
            settings.lastMorningRitualDate = Date()
            try? context.save()
        }
    }
}

struct StageLoggedChip: Equatable {
    var mealIDs: [UUID]
    var name: String
    var calories: Double
    var proteinG: Double
}

enum StageChipMath {
    struct Totals: Equatable {
        var name: String
        var calories: Double
        var protein: Double
    }

    /// True only when every saved row for this log is in hand. One of two burgers is not the plate.
    static func includesEveryRow(found: Int, expected: Int) -> Bool {
        expected > 0 && found == expected
    }

    static func aggregate(names: [String], calories: [Double], protein: [Double]) -> Totals {
        let name: String
        if names.isEmpty {
            name = "Meal"
        } else if names.count == 1 {
            name = names[0]
        } else {
            name = names.joined(separator: ", ")
        }
        return Totals(
            name: name,
            calories: calories.reduce(0, +),
            protein: protein.reduce(0, +)
        )
    }
}

enum StageLogCopy {
    static func calorieProgress(eaten: Double, goal: Double) -> String {
        "\(grouped(eaten)) / \(grouped(goal)) cal"
    }

    static func protein(grams: Double) -> String {
        "\(grouped(grams))g protein"
    }

    static func chipDetail(calories: Double, protein: Double) -> String {
        "\(grouped(calories)) cal  \(grouped(protein))g protein"
    }

    private static func grouped(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number.grouping(.automatic))
    }
}

private struct PulseRing: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: false)) { timeline in
            let wave = (sin(timeline.date.timeIntervalSinceReferenceDate * 3) + 1) / 2
            Circle()
                .stroke(BrandTheme.purple.opacity(0.35 + 0.5 * wave), lineWidth: 3)
                .scaleEffect(0.92 + 0.16 * wave)
        }
    }
}

// MARK: - Stage screen pieces

enum StageLarry {
    /// Resting pose: full-body yell, pointing at you.
    static let restingPose: LarryVoicePose = .yell
    static let listenCycle: [LarryVoicePose] = [.yell, .scowl, .pointing]
    /// Share of the safe-area height the stage takes above the thread sheet.
    static let stageShare: CGFloat = 0.38
    static let stickerLines = [
        "NO DESSERT!",
        "LOG IT!",
        "NO CHEAT DAY!",
        "FORK DOWN!",
        "MACROS DON'T LIE!",
    ]

    static func stageHeight(forSafeHeight height: CGFloat) -> CGFloat {
        min(max(height * stageShare, 250), 330)
    }

    static let compactStageHeight: CGFloat = 54

    static func stageHeight(forSafeHeight height: CGFloat, compact: Bool) -> CGFloat {
        let full = stageHeight(forSafeHeight: height)
        return compact ? min(full, compactStageHeight) : full
    }

    static func stickerLine(turn: Int) -> String {
        stickerLines[abs(turn) % stickerLines.count]
    }
}

enum StageTheme {
    static let screen = Color(red: 8 / 255, green: 5 / 255, blue: 15 / 255)
    static let userBubble = Color(red: 138 / 255, green: 36 / 255, blue: 216 / 255)
    static let larryBubble = Color(red: 42 / 255, green: 32 / 255, blue: 64 / 255)
    static let larryLatest = Color(red: 58 / 255, green: 39 / 255, blue: 96 / 255)
    static let pinkBorder = Color(red: 1, green: 120 / 255, blue: 200 / 255)
    static let hotPink = Color(red: 1, green: 20 / 255, blue: 147 / 255)
    static let angryRed = Color(red: 1, green: 50 / 255, blue: 80 / 255)
    static let chipFill = Color(red: 74 / 255, green: 32 / 255, blue: 144 / 255)
    static let chipBorder = Color(red: 206 / 255, green: 150 / 255, blue: 1)
    static let loggedCyan = Color(red: 125 / 255, green: 243 / 255, blue: 1)
    static let checkCyan = Color(red: 0, green: 229 / 255, blue: 1)
    static let orbStart = Color(red: 160 / 255, green: 32 / 255, blue: 240 / 255)
    static let orbEnd = Color(red: 210 / 255, green: 28 / 255, blue: 196 / 255)
    static let controlFill = Color(red: 40 / 255, green: 30 / 255, blue: 62 / 255)
    static let stickerRed = Color(red: 229 / 255, green: 20 / 255, blue: 47 / 255)
    static let sheetTop = Color(red: 26 / 255, green: 17 / 255, blue: 44 / 255)
    static let sheetBottom = Color(red: 12 / 255, green: 8 / 255, blue: 22 / 255)
    static let sheetEdge = Color(red: 214 / 255, green: 150 / 255, blue: 1)
}

/// Dark purple stage: spotlight, red angry glow, neon perspective floor.
struct StageBackdrop: View {
    var compact: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(
                    colors: [Color(red: 22 / 255, green: 10 / 255, blue: 42 / 255), Color(red: 11 / 255, green: 6 / 255, blue: 20 / 255)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [StageTheme.orbStart.opacity(0.42), .clear],
                    center: .top,
                    startRadius: 0,
                    endRadius: w * 0.95
                )
                SpotlightBeam()
                    .fill(LinearGradient(
                        colors: [Color(red: 1, green: 200 / 255, blue: 230 / 255).opacity(0.24), Color(red: 1, green: 200 / 255, blue: 230 / 255).opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .frame(width: w * 0.86, height: h * 0.86)
                    .position(x: w / 2, y: h * 0.12 + h * 0.43)
                RadialGradient(
                    colors: [StageTheme.angryRed.opacity(0.38), .clear],
                    center: UnitPoint(x: 0.5, y: 0.52),
                    startRadius: 0,
                    endRadius: h * 0.5
                )
                NeonGridFloor()
                    .frame(width: w, height: h * 0.3)
                    .position(x: w / 2, y: h - h * 0.15)
                    .opacity(compact ? 0 : 1)
            }
        }
        .accessibilityHidden(true)
    }
}

struct SpotlightBeam: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.62, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct NeonGridFloor: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let vanish = CGPoint(x: w / 2, y: -h * 1.4)
            let pink = Color(red: 1, green: 40 / 255, blue: 160 / 255)
            let violet = Color(red: 176 / 255, green: 80 / 255, blue: 1)
            ctx.addFilter(.shadow(color: pink.opacity(0.8), radius: 3))
            for i in -12...12 {
                let bottomX = w / 2 + CGFloat(i) * w / 6.5
                let t = (0 - vanish.y) / (h - vanish.y)
                let topX = vanish.x + (bottomX - vanish.x) * t
                var line = Path()
                line.move(to: CGPoint(x: topX, y: 0))
                line.addLine(to: CGPoint(x: bottomX, y: h))
                ctx.stroke(line, with: .color(pink.opacity(0.6)), lineWidth: 1.4)
            }
            var y: CGFloat = 0
            var gap: CGFloat = 5
            while y <= h {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: w, y: y))
                ctx.stroke(line, with: .color(violet.opacity(0.6)), lineWidth: 1.4)
                y += gap
                gap *= 1.5
            }
        }
        .mask(LinearGradient(colors: [.black, .black.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
    }
}

struct StageSticker: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .black))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(StageTheme.stickerRed, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.5), radius: 8, y: 5)
            .rotationEffect(.degrees(7))
    }
}

/// The comic anger vein. Drawn, so it never depends on an emoji font.
struct AngerMark: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = min(rect.width, rect.height) * 0.4
        let corners: [(CGPoint, Angle, Angle)] = [
            (CGPoint(x: rect.maxX, y: rect.minY), .degrees(95), .degrees(175)),
            (CGPoint(x: rect.maxX, y: rect.maxY), .degrees(185), .degrees(265)),
            (CGPoint(x: rect.minX, y: rect.maxY), .degrees(275), .degrees(355)),
            (CGPoint(x: rect.minX, y: rect.minY), .degrees(5), .degrees(85)),
        ]
        for (center, start, end) in corners {
            var arc = Path()
            arc.addArc(center: center, radius: r, startAngle: start, endAngle: end, clockwise: false)
            p.addPath(arc)
        }
        return p
    }
}

struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct StageSheetBackground: View {
    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 32, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 32, style: .continuous)
        shape
            .fill(LinearGradient(colors: [StageTheme.sheetTop.opacity(0.97), StageTheme.sheetBottom.opacity(0.99)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.stroke(StageTheme.sheetEdge.opacity(0.45), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.55), radius: 20, y: -8)
            .ignoresSafeArea(edges: .bottom)
    }
}

// MARK: - Quick add

struct QuickAddSource: Equatable {
    var name: String
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var loggedAt: Date

    init(name: String, calories: Double, proteinG: Double, carbsG: Double = 0, fatG: Double = 0, loggedAt: Date) {
        self.name = name
        self.calories = calories
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.loggedAt = loggedAt
    }

    init(meal: Meal) {
        self.init(name: meal.name, calories: meal.calories, proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG, loggedAt: meal.loggedAt)
    }
}

struct QuickAddFood: Identifiable, Equatable {
    let key: String
    let name: String
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    var id: String { key }
}

/// Yesterday's meals first, then the most frequent from the last week. Deduped by name.
enum QuickAddPicker {
    static let limit = 8
    static let lookbackDays = 7
    static let reactions = [
        "Again? Fine. Logged.",
        "Same thing again. Shocking. Logged.",
        "Creature of habit. Logged.",
        "Logged. Don't make me regret it.",
        "Copy and paste eating. Fine. Logged.",
    ]

    static func key(for name: String) -> String {
        name.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func pick(
        from sources: [QuickAddSource],
        now: Date = Date(),
        calendar: Calendar = .current,
        limit: Int = QuickAddPicker.limit
    ) -> [QuickAddFood] {
        let startToday = calendar.startOfDay(for: now)
        guard let startYesterday = calendar.date(byAdding: .day, value: -1, to: startToday),
              let windowStart = calendar.date(byAdding: .day, value: -lookbackDays, to: startToday) else { return [] }
        let usable = sources.filter {
            !key(for: $0.name).isEmpty && $0.calories > 0 && $0.loggedAt >= windowStart && $0.loggedAt <= now
        }
        var seen = Set<String>()
        var picked: [QuickAddFood] = []
        func add(_ source: QuickAddSource) {
            let k = key(for: source.name)
            guard picked.count < limit, !seen.contains(k) else { return }
            seen.insert(k)
            picked.append(QuickAddFood(
                key: k,
                name: source.name.trimmingCharacters(in: .whitespacesAndNewlines),
                calories: source.calories,
                proteinG: source.proteinG,
                carbsG: source.carbsG,
                fatG: source.fatG
            ))
        }
        usable
            .filter { $0.loggedAt >= startYesterday && $0.loggedAt < startToday }
            .sorted { $0.loggedAt < $1.loggedAt }
            .forEach(add)
        var groups: [String: (count: Int, latest: QuickAddSource)] = [:]
        for source in usable {
            let k = key(for: source.name)
            if var group = groups[k] {
                group.count += 1
                if source.loggedAt > group.latest.loggedAt { group.latest = source }
                groups[k] = group
            } else {
                groups[k] = (1, source)
            }
        }
        groups.values
            .sorted { a, b in a.count != b.count ? a.count > b.count : a.latest.loggedAt > b.latest.loggedAt }
            .forEach { add($0.latest) }
        return picked
    }

    static func makeMeal(from food: QuickAddFood, at date: Date = Date()) -> Meal {
        Meal(
            name: food.name,
            calories: food.calories,
            proteinG: food.proteinG,
            carbsG: food.carbsG,
            fatG: food.fatG,
            loggedAt: date,
            isEstimate: false,
            nutritionSource: "quick_add"
        )
    }

    static func reaction(turn: Int) -> String {
        reactions[abs(turn) % reactions.count]
    }

    static func shortName(_ name: String, max: Int = 22) -> String {
        guard name.count > max else { return name }
        return String(name.prefix(max - 3)).trimmingCharacters(in: .whitespaces) + "..."
    }

    static func chipLabel(_ food: QuickAddFood) -> String {
        "\(Int(food.calories.rounded()).formatted(.number.grouping(.automatic))) cal"
    }
}

/// Horizontal row of one tap re-log chips. Used on Larry's stage and on Today.
struct QuickAddChipRow: View {
    let foods: [QuickAddFood]
    var title: String? = nil
    let onTap: (QuickAddFood) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .heavy))
                    .kerning(1)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 16)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(foods) { food in
                        Button { onTap(food) } label: {
                            HStack(spacing: 6) {
                                FoodSymbolIcon(name: food.name, size: 14)
                                    .frame(width: 18, height: 18)
                                Text(QuickAddPicker.shortName(food.name))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .fixedSize()
                                Text(QuickAddPicker.chipLabel(food))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.72))
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.09), in: Capsule())
                            .overlay(Capsule().stroke(StageTheme.chipBorder.opacity(0.4), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Quick add \(food.name), \(QuickAddPicker.chipLabel(food))")
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
    }
}

// MARK: - Budget numbers for the chat model

/// Exact numbers the top line shows, handed to the model so it never does its own remaining math.
enum LarryBudgetNote {
    static func text(consumed: MacroTotals, goal: MacroGoalPayload?) -> String? {
        guard let goal, goal.calories > 0 else { return nil }
        let left = DaySummaryService.remaining(consumed: consumed, goal: goal)
        let leftCalories: String
        if left.calories >= 0 {
            leftCalories = "Remaining today: \(n(left.calories)) cal"
        } else {
            leftCalories = "Over today's target by \(n(-left.calories)) cal"
        }
        let leftProtein = left.proteinG >= 0
            ? "\(n(left.proteinG)) g protein still to eat"
            : "protein target already beaten by \(n(-left.proteinG)) g"
        return "App numbers right now. Use them exactly and do not recompute them. "
            + "Today's food target: \(n(goal.calories)) cal and \(n(goal.proteinG)) g protein. "
            + "Eaten so far, already including any food the app just logged from the latest message: \(n(consumed.calories)) cal and \(n(consumed.proteinG)) g protein. "
            + "\(leftCalories), \(leftProtein). "
            + "If you mention what is left, say exactly these remaining numbers. Never call one meal's calories the remaining budget, and never subtract the latest meal again."
    }

    private static func n(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number.grouping(.automatic))
    }
}

/// Food icon drawn with SF Symbols. Color emoji showed as "?" boxes, so these use symbols instead.
struct FoodSymbolIcon: View {
    let name: String
    var size: CGFloat = 15

    var body: some View {
        Image(systemName: FoodSymbolIcon.symbol(for: FoodIconMapper.badge(for: name).category))
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white.opacity(0.92))
            .accessibilityHidden(true)
    }

    static func symbol(for category: FoodIconCategory) -> String {
        switch category {
        case .vegetable, .salad, .apple, .banana: return "leaf.fill"
        case .coffee: return "cup.and.saucer.fill"
        case .milk, .drink, .smoothie: return "waterbottle.fill"
        case .snack, .dessert: return "birthday.cake.fill"
        case .honey, .chicken, .rice, .egg, .bread, .oats, .protein, .pizza, .burger, .fish, .steak, .pasta, .plate:
            return "fork.knife"
        }
    }
}
