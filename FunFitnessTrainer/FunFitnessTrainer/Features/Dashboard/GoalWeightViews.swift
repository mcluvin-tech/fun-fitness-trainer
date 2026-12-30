import Charts
import SwiftUI

struct GoalWeightCard: View {
    var snapshot: GoalWeightSnapshot
    var onTap: () -> Void

    private let muted = Color(red: 185 / 255, green: 175 / 255, blue: 200 / 255)
    private let pink = Color(red: 1, green: 20 / 255, blue: 147 / 255)

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    LarryAvatarView(portrait: .happy, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GOAL WEIGHT")
                            .font(.system(size: 11.5, weight: .black))
                            .tracking(0.9)
                            .foregroundStyle(Color(red: 0, green: 229 / 255, blue: 1))
                        Text(tagline)
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(BrandTheme.homePrimaryText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                HStack(alignment: .center, spacing: 8) {
                    weightStat(snapshot.displayCurrent, label: "NOW", color: .white, alignment: .leading)
                    Spacer(minLength: 0)
                    Text("\(snapshot.displayToGo) \(snapshot.unitLabel) to go")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(Color(red: 1, green: 80 / 255, blue: 176 / 255))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(pink.opacity(0.15), in: Capsule())
                        .overlay(Capsule().strokeBorder(pink.opacity(0.35), lineWidth: 1))
                    Spacer(minLength: 0)
                    weightStat(snapshot.displayGoal, label: "GOAL", color: Color(red: 0, green: 229 / 255, blue: 1), alignment: .trailing)
                }
                if let date = snapshot.targetDate {
                    Text(GoalWeightMath.countdown(
                        eventName: snapshot.eventName,
                        days: GoalWeightMath.daysUntil(date)
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BrandTheme.homeSecondaryText)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 14 / 255, green: 7 / 255, blue: 25 / 255).opacity(0.42))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("todayGoalWeight")
    }

    private func weightStat(_ value: Int, label: String, color: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(value)")
                    .font(.system(size: 27, weight: .black))
                    .tracking(-0.5)
                    .foregroundStyle(color)
                Text(snapshot.unitLabel)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(muted)
            }
            Text(label)
                .font(.system(size: 11, weight: .heavy))
                .tracking(0.5)
                .foregroundStyle(muted)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }

    private var tagline: String {
        "You gonna make \(snapshot.displayGoal), little buddy?"
    }
}

struct GoalWeightPopup: View {
    var snapshot: GoalWeightSnapshot
    var caption: String
    var onDismiss: () -> Void
    var onLogWeight: () -> Void
    var onMute: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 16) {
                Image("LarryVoiceYell")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 220)
                    .accessibilityHidden(true)
                Text("LARRY IS TALKING")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(BrandTheme.teal)
                Text(caption)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BrandTheme.homePrimaryText)
                    .multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    Button("Shut up, Larry", action: onDismiss)
                        .buttonStyle(.bordered)
                    Button("Log my weight", action: onLogWeight)
                        .buttonStyle(.borderedProminent)
                        .tint(BrandTheme.magenta)
                }
                Button("Mute", action: onMute)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BrandTheme.homeSecondaryText)
            }
            .padding(20)
            .background(BrandTheme.homeCardSolid, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 24)
        }
    }
}

struct GoalWeightSheet: View {
    @Bindable var settings: UserSettings
    var onClose: () -> Void

    @State private var current: Double
    @State private var goal: Double
    @State private var eventName: String
    @State private var date: Date
    @State private var editingCurrent = false
    @State private var pickingDate = false
    @State private var rulerAnchor: Double?
    @State private var lastHapticPound: Int

    init(settings: UserSettings, onClose: @escaping () -> Void) {
        self.settings = settings
        self.onClose = onClose
        let imperial = settings.usesImperialUnits
        let currentValue = Double(GoalWeightMath.display(settings.weightKg, imperial: imperial))
        let goalValue = Double(GoalWeightMath.display(settings.effectiveGoalWeightKg, imperial: imperial))
        _current = State(initialValue: currentValue)
        _goal = State(initialValue: goalValue)
        _eventName = State(initialValue: settings.goalEventName ?? "")
        _date = State(initialValue: settings.goalTargetDate ?? Date().addingTimeInterval(60 * 60 * 24 * 84))
        _lastHapticPound = State(initialValue: Int(goalValue.rounded()))
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.05, blue: 0.18),
                    Color(red: 0.05, green: 0.03, blue: 0.10),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(spacing: 18) {
                        currentPill
                        GoalDial(
                            value: goal,
                            current: current,
                            unit: unit,
                            gapText: gapText
                        )
                        ruler
                        larryBubble
                        projectedPath
                        dateRow
                        eventRow
                        planCard
                        saveButton
                        Text("Larry pins this on Today and reminds you. Loudly.")
                            .font(.caption)
                            .foregroundStyle(BrandTheme.homeTertiaryText)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 28)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $editingCurrent) {
            currentEditor
                .presentationDetents([.height(240)])
        }
        .sheet(isPresented: $pickingDate) {
            NavigationStack {
                DatePicker("Target date", selection: $date, in: Date()..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding()
                    .navigationTitle("Target date")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { pickingDate = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var unit: String { settings.usesImperialUnits ? "lb" : "kg" }

    private var bounds: (lower: Double, upper: Double) {
        settings.usesImperialUnits ? (70, 450) : (30, 200)
    }

    private var daysLeft: Int { GoalWeightMath.daysUntil(date) }

    private var gapText: String {
        GoalWeightSetupMath.gapLabel(current: current, goal: goal, unit: unit)
    }

    private var signedWeekly: Double {
        let weeks = GoalWeightSetupMath.weeks(days: daysLeft)
        guard weeks > 0 else { return 0 }
        return (goal - current) / weeks
    }

    private var header: some View {
        ZStack {
            Text("Goal weight")
                .font(.headline.weight(.bold))
                .foregroundStyle(BrandTheme.homePrimaryText)
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.bold))
                        .foregroundStyle(BrandTheme.homePrimaryText)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .accessibilityLabel("Close")
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var currentPill: some View {
        HStack(spacing: 8) {
            Text("Current")
                .foregroundStyle(BrandTheme.homeSecondaryText)
            Text("\(shown(current)) \(unit)")
                .fontWeight(.heavy)
                .foregroundStyle(BrandTheme.homePrimaryText)
            Button("Edit") { editingCurrent = true }
                .font(.caption.weight(.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(BrandTheme.teal.opacity(0.25), in: Capsule())
                .foregroundStyle(BrandTheme.teal)
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.06), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Current weight \(shown(current)) \(unit)")
    }

    private var ruler: some View {
        VStack(spacing: 8) {
            Text("SWIPE TO CHANGE GOAL")
                .font(.caption2.weight(.heavy))
                .tracking(1.2)
                .foregroundStyle(BrandTheme.homeTertiaryText)
            GoalRuler(value: $goal, lower: bounds.lower, upper: bounds.upper)
                .frame(height: 64)
                .gesture(rulerDrag)
                .accessibilityLabel("Goal weight ruler")
                .accessibilityValue("\(shown(goal)) \(unit)")
                .accessibilityAdjustableAction { direction in
                    let delta = direction == .increment ? 1.0 : -1.0
                    setGoal(goal + delta, haptic: true)
                }
        }
    }

    private var rulerDrag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let start = rulerAnchor ?? goal
                if rulerAnchor == nil { rulerAnchor = goal }
                let next = start - Double(drag.translation.width) / 14
                setGoal(next, haptic: true)
            }
            .onEnded { _ in
                rulerAnchor = nil
            }
    }

    private var larryBubble: some View {
        HStack(alignment: .top, spacing: 10) {
            LarryAvatarView(portrait: .intense, size: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text("Larry")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(BrandTheme.teal)
                Text(GoalWeightSetupMath.roast(goalAmount: gapText, eventName: eventName))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandTheme.homePrimaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandTheme.homeCardSolid, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var projectedPath: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Projected path")
                .font(.headline.weight(.bold))
            Text("\(shown(current)) \(unit) today to \(shown(goal)) \(unit) by \(date.formatted(.dateTime.month(.abbreviated).day()))")
                .font(.caption)
                .foregroundStyle(BrandTheme.homeSecondaryText)
            Chart(pathPoints) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Weight", point.weight)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(
                    LinearGradient(
                        colors: [BrandTheme.magenta, BrandTheme.teal],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .lineStyle(StrokeStyle(lineWidth: 3))
            }
            .chartYScale(domain: chartDomain)
            .frame(height: 140)
            .accessibilityLabel("Projected path from \(shown(current)) to \(shown(goal)) \(unit)")
        }
        .padding(14)
        .background(BrandTheme.homeCardSolid, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var dateRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TARGET DATE")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(BrandTheme.homeTertiaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    dateChip(title: "8 weeks", subtitle: subtitle(weeks: 8), weeks: 8)
                    dateChip(title: "12 weeks", subtitle: subtitle(weeks: 12), weeks: 12)
                    Button { pickingDate = true } label: {
                        chipLabel(title: "Pick date", subtitle: date.formatted(.dateTime.month(.abbreviated).day()), selected: !isWeekPreset)
                    }
                    .accessibilityLabel("Pick a target date")
                }
            }
        }
    }

    private var eventRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "flag.fill")
                .foregroundStyle(BrandTheme.magenta)
            TextField("Event name, optional", text: $eventName)
                .textFieldStyle(.plain)
                .foregroundStyle(BrandTheme.homePrimaryText)
        }
        .padding(12)
        .background(BrandTheme.homeCardSolid, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var planCard: some View {
        let losing = GoalWeightSetupMath.direction(current: current, goal: goal) != .gain
        let pace = GoalWeightSetupMath.pacePerWeek(current: current, goal: goal, days: daysLeft)
        let aggressive = daysLeft > 0 && GoalWeightSetupMath.direction(current: current, goal: goal) != .hold
            && GoalWeightSetupMath.isAggressive(pacePerWeek: pace, losing: losing)
        let calories = GoalCalculator.previewDailyCalories(
            settings: settings,
            currentKg: settings.usesImperialUnits ? GoalWeightMath.kilograms(fromLb: current) : current,
            weeklyLb: signedWeekly
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your plan")
                    .font(.headline.weight(.bold))
                Spacer()
                Text(aggressive ? "Too fast" : "Steady pace")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((aggressive ? Color.orange : Color.green).opacity(0.22), in: Capsule())
                    .foregroundStyle(aggressive ? Color.orange : Color.green)
            }
            HStack {
                planStat(value: shown(abs(goal - current)), caption: losing && goal != current ? "to lose" : (goal == current ? "change" : "to gain"))
                planStat(value: String(format: "%.1f", GoalWeightSetupMath.weeks(days: max(daysLeft, 0))), caption: "wk")
                planStat(value: String(format: "%.1f", pace), caption: "\(unit)/wk")
                planStat(value: calories.formatted(), caption: "cal")
            }
            if aggressive {
                Text("That pace is aggressive. A later date is easier to keep.")
                    .font(.caption)
                    .foregroundStyle(Color.orange.opacity(0.9))
            }
        }
        .padding(14)
        .background(BrandTheme.homeCardSolid, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var saveButton: some View {
        Button(action: save) {
            Text("Save goal")
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    LinearGradient(
                        colors: [BrandTheme.magenta, BrandTheme.purple],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: Capsule()
                )
        }
        .accessibilityLabel("Save goal")
    }

    private var currentEditor: some View {
        VStack(spacing: 16) {
            Text("Current weight")
                .font(.headline)
            HStack {
                Button { current = GoalWeightSetupMath.snap(current - 1, lower: bounds.lower, upper: bounds.upper) } label: {
                    Image(systemName: "minus")
                }
                Text("\(shown(current)) \(unit)")
                    .font(.title.weight(.bold))
                    .frame(maxWidth: .infinity)
                Button { current = GoalWeightSetupMath.snap(current + 1, lower: bounds.lower, upper: bounds.upper) } label: {
                    Image(systemName: "plus")
                }
            }
            .font(.title3)
            Button("Done") { editingCurrent = false }
                .buttonStyle(.borderedProminent)
                .tint(BrandTheme.magenta)
        }
        .padding(24)
        .presentationBackground(BrandTheme.homeCardSolid)
    }

    private var pathPoints: [GoalPathPoint] {
        let samples = 16
        let start = Date()
        let end = max(date, start)
        let span = end.timeIntervalSince(start)
        return (0..<samples).map { index in
            let t = Double(index) / Double(samples - 1)
            let eased = t * t * (3 - 2 * t)
            return GoalPathPoint(
                index: index,
                date: start.addingTimeInterval(span * t),
                weight: current + (goal - current) * eased
            )
        }
    }

    private var chartDomain: ClosedRange<Double> {
        let low = min(current, goal) - 4
        let high = max(current, goal) + 4
        return low...max(high, low + 1)
    }

    private var isWeekPreset: Bool {
        let calendar = Calendar.current
        return calendar.isDate(date, inSameDayAs: dateAfter(weeks: 8))
            || calendar.isDate(date, inSameDayAs: dateAfter(weeks: 12))
    }

    private func dateChip(title: String, subtitle: String, weeks: Int) -> some View {
        let selected = Calendar.current.isDate(date, inSameDayAs: dateAfter(weeks: weeks))
        return Button {
            date = dateAfter(weeks: weeks)
        } label: {
            chipLabel(title: title, subtitle: subtitle, selected: selected)
        }
        .accessibilityLabel("\(title), \(subtitle)")
    }

    private func chipLabel(title: String, subtitle: String, selected: Bool) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.bold))
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(BrandTheme.homeSecondaryText)
        }
        .foregroundStyle(BrandTheme.homePrimaryText)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(BrandTheme.homeCardSolid, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(selected ? BrandTheme.magenta : Color.white.opacity(0.08), lineWidth: selected ? 2 : 1)
        )
    }

    private func planStat(value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline.weight(.heavy))
                .foregroundStyle(BrandTheme.homePrimaryText)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(BrandTheme.homeSecondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subtitle(weeks: Int) -> String {
        dateAfter(weeks: weeks).formatted(.dateTime.month(.abbreviated).day())
    }

    private func dateAfter(weeks: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: weeks * 7, to: Calendar.current.startOfDay(for: Date())) ?? Date()
    }

    private func shown(_ value: Double) -> String {
        abs(value - value.rounded()) < 0.05 ? String(Int(value.rounded())) : String(format: "%.1f", value)
    }

    private func setGoal(_ raw: Double, haptic: Bool) {
        let next = GoalWeightSetupMath.snap(raw, lower: bounds.lower, upper: bounds.upper)
        let whole = Int(next.rounded())
        if haptic, whole != lastHapticPound {
            lastHapticPound = whole
            HomeHaptics.light()
        }
        goal = next
    }

    private func save() {
        let imperial = settings.usesImperialUnits
        let currentKg = imperial ? GoalWeightMath.kilograms(fromLb: current) : current
        let goalKg = imperial ? GoalWeightMath.kilograms(fromLb: goal) : goal
        let previous = settings.weightKg
        if settings.startingWeightKg == nil {
            settings.startingWeightKg = currentKg
        }
        settings.weightKg = currentKg
        settings.goalWeightKg = goalKg
        let trimmed = eventName.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.goalEventName = trimmed.isEmpty ? nil : trimmed
        settings.goalTargetDate = date
        let delta = currentKg - previous
        let preferred = delta < -0.2 ? "weight_down" : (delta > 0.2 ? "weight_up" : "weight_same")
        LarryVoicePlayer.shared.playResolved(lineID: preferred, trigger: "weight_logged")
        onClose()
    }
}

private struct GoalPathPoint: Identifiable {
    var index: Int
    var date: Date
    var weight: Double
    var id: Int { index }
}

private struct GoalDial: View {
    var value: Double
    var current: Double
    var unit: String
    var gapText: String

    var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 - 8
                for tick in 0..<72 {
                    let angle = (Double(tick) / 72) * .pi * 2 - .pi / 2
                    let inner = radius - (tick % 6 == 0 ? 12 : 7)
                    var path = Path()
                    path.move(to: point(center, radius: inner, angle: angle))
                    path.addLine(to: point(center, radius: radius, angle: angle))
                    context.stroke(path, with: .color(.white.opacity(tick % 6 == 0 ? 0.35 : 0.14)), lineWidth: 1)
                }
            }
            Circle()
                .trim(from: 0.12, to: trimEnd)
                .stroke(
                    AngularGradient(
                        colors: [BrandTheme.magenta.opacity(0.2), BrandTheme.magenta, Color.white],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                )
                .rotationEffect(.degrees(90))
                .padding(18)
                .shadow(color: BrandTheme.magenta.opacity(0.7), radius: 10)
            Circle()
                .fill(Color.white)
                .frame(width: 14, height: 14)
                .shadow(color: BrandTheme.magenta, radius: 6)
                .offset(knobOffset)
            VStack(spacing: 2) {
                Text("GOAL WEIGHT")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(BrandTheme.magenta)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(displayValue)
                        .font(.system(size: 56, weight: .heavy, design: .rounded))
                    Text(unit)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(BrandTheme.homeSecondaryText)
                }
                .foregroundStyle(.white)
                Text(gapText)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(BrandTheme.teal)
            }
        }
        .frame(height: 250)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal weight dial")
        .accessibilityValue("\(displayValue) \(unit). \(gapText)")
    }

    private var displayValue: String {
        abs(value - value.rounded()) < 0.05 ? String(Int(value.rounded())) : String(format: "%.1f", value)
    }

    private var fraction: Double {
        let span = 50.0
        let raw = (value - (current - span)) / (span * 2)
        return min(1, max(0.08, raw))
    }

    private var trimEnd: Double { 0.12 + 0.76 * fraction }

    private var knobOffset: CGSize {
        let degrees = 90 + (0.12 + 0.76 * fraction) * 360
        let radians = degrees * .pi / 180
        let radius: CGFloat = 107
        return CGSize(width: CGFloat(cos(radians)) * radius, height: CGFloat(sin(radians)) * radius)
    }

    private func point(_ center: CGPoint, radius: CGFloat, angle: Double) -> CGPoint {
        CGPoint(x: center.x + CGFloat(cos(angle)) * radius, y: center.y + CGFloat(sin(angle)) * radius)
    }
}

private struct GoalRuler: View {
    @Binding var value: Double
    var lower: Double
    var upper: Double

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
            Canvas { context, size in
                let center = size.width / 2
                let pointsPerUnit: CGFloat = 14
                var mark = lower
                while mark <= upper + 0.001 {
                    let x = center + CGFloat(mark - value) * pointsPerUnit
                    if x > -30, x < size.width + 30 {
                        let major = abs(mark.truncatingRemainder(dividingBy: 5)) < 0.001
                            || abs(mark.truncatingRemainder(dividingBy: 5) - 5) < 0.001
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: major ? 8 : 18))
                        path.addLine(to: CGPoint(x: x, y: 36))
                        context.stroke(path, with: .color(.white.opacity(major ? 0.7 : 0.25)), lineWidth: major ? 2 : 1)
                        if major {
                            let label = Text("\(Int(mark.rounded()))")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.white.opacity(0.7))
                            context.draw(label, at: CGPoint(x: x, y: 50), anchor: .center)
                        }
                    }
                    mark += 0.5
                }
            }
            .frame(width: width, height: 64)
            Rectangle()
                .fill(BrandTheme.magenta)
                .frame(width: 3, height: 36)
                .shadow(color: BrandTheme.magenta, radius: 6)
                .position(x: width / 2, y: 20)
                .allowsHitTesting(false)
            }
        }
    }
}
