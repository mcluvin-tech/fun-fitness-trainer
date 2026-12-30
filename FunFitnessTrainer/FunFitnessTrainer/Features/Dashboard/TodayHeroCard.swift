import SwiftUI

struct TodayHeroProgress {
    let eaten: Double
    let target: Double

    var fraction: Double {
        guard eaten.isFinite, target.isFinite else { return 0 }
        return min(max(MacroTrackingEngine.percentOfTarget(consumed: eaten, target: target) / 100, 0), 1)
    }

    var isOver: Bool { eaten.isFinite && target.isFinite && eaten > target }

    var overflowFraction: Double {
        guard isOver, target > 0 else { return 0 }
        return min(1, (eaten - target) / target)
    }

    static func calories(_ consumed: MacroTotals, _ goal: MacroGoalPayload) -> TodayHeroProgress {
        TodayHeroProgress(eaten: consumed.calories, target: goal.calories)
    }
}

private extension Color {
    init(todayHex hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255
        )
    }

    static let todayPink = Color(todayHex: 0xff1493)
    static let todayPinkText = Color(todayHex: 0xff65ba)
    static let todayBlue = Color(todayHex: 0x00b4ff)
    static let todayTeal = Color(todayHex: 0x00e5ff)
    static let todayPurple = Color(todayHex: 0xb02eff)
    static let todayMuted = Color(todayHex: 0xc5bad1)
    static let todayOver = Color(todayHex: 0xff9f43)
}

private struct TodayHalfArc: Shape {
    var progress: Double
    var radiusOffset: CGFloat = 0

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    static func geometry(in size: CGSize) -> (center: CGPoint, radius: CGFloat, stroke: CGFloat) {
        let scale = min(size.width / 396, 1.12)
        let stroke = 19 * scale
        let radius = max(1, min(145 * scale, size.width / 2 - stroke))
        return (CGPoint(x: size.width / 2, y: radius + stroke + 4), radius, stroke)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let p = min(max(progress, 0), 1)
        guard p > 0 else { return path }
        let g = Self.geometry(in: rect.size)
        let r = g.radius + radiusOffset
        let steps = max(2, Int(ceil(120 * p)))
        for i in 0...steps {
            let angle = Double.pi + Double.pi * p * Double(i) / Double(steps)
            let point = CGPoint(
                x: g.center.x + r * CGFloat(cos(angle)),
                y: g.center.y + r * CGFloat(sin(angle))
            )
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// One layout pass keeps the semicircle and its labels proportional without fixed screen sizes.
private struct TodayGaugeLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 396
        let g = TodayHalfArc.geometry(in: CGSize(width: width, height: 0))
        return CGSize(width: width, height: g.center.y + 30)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(
                at: bounds.origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
            )
        }
    }
}

struct TodayHeroCard: View {
    let consumed: MacroTotals
    let goal: MacroGoalPayload?
    let pace: String
    let settings: UserSettings?
    let pulseKind: MacroGoalKind?
    let onDiet: () -> Void
    let onExplain: (MacroGoalKind) -> Void
    let onFocusChange: (MacroGoalKind?) -> Void
    let onGoal: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var appeared = false
    @State private var selectedKind: MacroGoalKind?
    @State private var completedKinds: Set<MacroGoalKind> = []

    var body: some View {
        VStack(spacing: 0) {
            if let goal {
                VStack(spacing: 14) {
                    gauge(goal)
                    statusRow(goal)
                        .padding(.horizontal, 18)
                    macros(goal)
                        .padding(.horizontal, 18)
                        .padding(.top, 4)
                }
                .padding(.top, 12)
                .padding(.bottom, 16)
            } else {
                Text("Finish onboarding to set your macro targets.")
                    .font(.subheadline)
                    .foregroundStyle(BrandTheme.homeSecondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .padding(.horizontal, 18)
            }

            if let settings {
                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(height: 1)
                    .accessibilityHidden(true)
                GoalWeightCard(snapshot: settings.goalSnapshot, onTap: onGoal)
            }
        }
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color(todayHex: 0x3d205b), location: 0),
                    .init(color: Color(todayHex: 0x2b1b40), location: 0.45),
                    .init(color: Color(todayHex: 0x21152f), location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color(todayHex: 0xcc91ff).opacity(0.20), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 14, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("todayHeroCard")
        .onAppear {
            guard !appeared else { return }
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.92, dampingFraction: 0.86)) {
                    appeared = true
                }
            }
            checkCompletions(for: consumed, haptic: false)
        }
        .onChange(of: consumed) { _, new in
            checkCompletions(for: new, haptic: true)
        }
    }

    private func gauge(_ goal: MacroGoalPayload) -> some View {
        let progress = TodayHeroProgress.calories(consumed, goal)
        let rem = MacroTrackingEngine.remaining(consumed: consumed, goal: goal)
        let eaten = MacroTrackingEngine.displayCalories(consumed.calories)
        let remaining = MacroTrackingEngine.displayCalories(max(rem.calories, 0))
        let over = MacroTrackingEngine.displayCalories(max(-rem.calories, 0))
        let isOver = rem.calories < 0
        let balance = isOver ? "\(over.formatted()) over" : "\(remaining.formatted()) remaining"

        return Button {
            onExplain(.calories)
            HomeHaptics.soft()
        } label: {
            TodayGaugeLayout {
                GeometryReader { geo in
                    let g = TodayHalfArc.geometry(in: geo.size)
                    ZStack(alignment: .topLeading) {
                        TodayHalfArc(progress: 1)
                            .stroke(Color.todayPink.opacity(0.22), style: StrokeStyle(lineWidth: g.stroke, lineCap: .round))

                        TodayHalfArc(progress: appeared ? progress.fraction : 0)
                            .stroke(Color.todayPink, style: StrokeStyle(lineWidth: g.stroke, lineCap: .round))
                            .shadow(color: Color.todayPink.opacity(pulseKind == .calories ? 0.55 : 0.16), radius: 6)

                        if isOver {
                            TodayHalfArc(
                                progress: appeared ? max(progress.overflowFraction, 0.025) : 0,
                                radiusOffset: g.stroke / 2 + 5
                            )
                            .stroke(Color.todayOver, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        }

                        Canvas { context, _ in
                            for i in 0...20 {
                                let angle = Double.pi + Double.pi * Double(i) / 20
                                let major = i % 5 == 0
                                let outer = g.radius - g.stroke / 2 - 8
                                let inner = outer - (major ? 10 : 5)
                                var tick = Path()
                                tick.move(to: CGPoint(x: g.center.x + outer * CGFloat(cos(angle)), y: g.center.y + outer * CGFloat(sin(angle))))
                                tick.addLine(to: CGPoint(x: g.center.x + inner * CGFloat(cos(angle)), y: g.center.y + inner * CGFloat(sin(angle))))
                                context.stroke(tick, with: .color(.white.opacity(major ? 0.40 : 0.18)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            }
                        }

                        VStack(spacing: 3) {
                            Text(eaten.formatted())
                                .font(.system(size: min(70, g.radius * 0.48), weight: .black))
                                .tracking(-2)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .contentTransition(.numericText())
                            Text("cal eaten")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Color(todayHex: 0xd7cce3))
                            Text(balance)
                                .font(.system(size: 16, weight: .heavy).monospacedDigit())
                                .foregroundStyle(isOver ? Color.todayOver : Color.todayPinkText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(.top, 9)
                        }
                        .frame(width: max(1, g.radius * 1.40))
                        .position(x: g.center.x, y: g.center.y - g.radius + (g.radius * 0.665))

                        Text("0")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.todayMuted)
                            .position(x: g.center.x - g.radius, y: g.center.y + 20)

                        Text(MacroTrackingEngine.displayCalories(goal.calories).formatted())
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.todayMuted)
                            .fixedSize()
                            .position(x: g.center.x + g.radius, y: g.center.y + 20)
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.82), value: consumed)
                }
            }
            .contentShape(Rectangle())
            .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(eaten) calories eaten, \(isOver ? "\(over) over" : "\(remaining) remaining"). \(pace)")
        .accessibilityValue("Daily target \(MacroTrackingEngine.displayCalories(goal.calories)) calories")
        .accessibilityHint("Shows why this calorie goal is set, and lets you lower it slightly")
        .accessibilityIdentifier("todayCalorieGauge")
    }

    @ViewBuilder
    private func dietControls(_ goal: MacroGoalPayload) -> some View {
        if let settings {
            Button(action: onDiet) {
                Text(settings.hasChosenDiet ? settings.dietStyle.displayName : "Choose a diet")
                    .font(.system(size: 12.5, weight: .heavy))
                    .foregroundStyle(Color.todayTeal)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(todayHex: 0x123f4d), in: Capsule())
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(settings.hasChosenDiet ? "Diet: \(settings.dietStyle.displayName)" : "Choose a diet")
            .accessibilityIdentifier("todayDietPicker")
        }

        Button {
            onExplain(.calories)
        } label: {
            Text("Why \(MacroTrackingEngine.displayCalories(goal.calories).formatted()) cal")
                .font(.system(size: 12.5, weight: .bold))
                .underline()
                .foregroundStyle(Color(todayHex: 0xff45ac))
                .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("todayCalorieExplanation")
    }

    private func statusRow(_ goal: MacroGoalPayload) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                dietControls(goal)
                Spacer(minLength: 0)
                Text(pace)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Color.todayTeal)
                    .fixedSize()
            }
            HStack(spacing: 8) {
                dietControls(goal)
                Spacer(minLength: 0)
                Text(pace)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.todayTeal)
                    .fixedSize()
            }
            HStack(alignment: .center, spacing: 12) {
                dietControls(goal)
                Text(pace)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.todayTeal)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func macros(_ goal: MacroGoalPayload) -> some View {
        VStack(spacing: 15) {
            macroRow("Protein", value: consumed.proteinG, target: goal.proteinG, color: .todayBlue, kind: .protein)
            macroRow("Carbs", value: consumed.carbsG, target: goal.carbsG, color: .todayTeal, kind: .carbs)
            macroRow("Fat", value: consumed.fatG, target: goal.fatG, color: .todayPurple, kind: .fat)

            if let kind = selectedKind {
                let value = values(for: kind, goal: goal)
                let difference = value.1 - value.0
                let pct = Int(MacroTrackingEngine.percentOfTarget(consumed: value.0, target: value.1).rounded())
                let text = difference >= 0
                    ? "\(MacroTrackingEngine.displayGrams(difference))g remaining"
                    : "\(MacroTrackingEngine.displayGrams(-difference))g over"
                HStack(spacing: 8) {
                    Text("\(text) · You’re \(pct)% there")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BrandTheme.homePrimaryText)
                    Spacer(minLength: 0)
                    Button("Why this goal?") { onExplain(kind) }
                        .font(BrandTheme.typeMeta.weight(.medium))
                        .foregroundStyle(BrandTheme.teal)
                        .buttonStyle(.plain)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func values(for kind: MacroGoalKind, goal: MacroGoalPayload) -> (Double, Double) {
        switch kind {
        case .calories: return (consumed.calories, goal.calories)
        case .protein: return (consumed.proteinG, goal.proteinG)
        case .carbs: return (consumed.carbsG, goal.carbsG)
        case .fat: return (consumed.fatG, goal.fatG)
        }
    }

    private func toggle(_ kind: MacroGoalKind, haptic: Bool) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8)) {
            selectedKind = selectedKind == kind ? nil : kind
        }
        onFocusChange(selectedKind)
        if haptic { HomeHaptics.soft() }
    }

    private func macroRow(_ title: String, value: Double, target: Double, color: Color, kind: MacroGoalKind) -> some View {
        let progress = TodayHeroProgress(eaten: value, target: target)
        let bar = GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.19))
                if progress.fraction > 0 && appeared {
                    Capsule()
                        .fill(color)
                        .frame(width: max(9, geo.size.width * progress.fraction))
                }
            }
        }
        .frame(height: 9)
        .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.82), value: value)
        .animation(reduceMotion ? nil : .spring(response: 0.92, dampingFraction: 0.86), value: appeared)

        let label = Text(title)
            .font(.system(size: 14, weight: .heavy))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

        let amount = HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(MacroTrackingEngine.displayGrams(value).formatted())
                .font(.system(size: 16, weight: .black))
                .foregroundStyle(progress.isOver ? Color.todayOver : .white)
            Text("/ \(MacroTrackingEngine.displayGrams(target).formatted())g")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.todayMuted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)

        return Button {
            toggle(kind, haptic: true)
        } label: {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(title).foregroundStyle(color)
                            Spacer()
                            Text("\(MacroTrackingEngine.displayGrams(value)) / \(MacroTrackingEngine.displayGrams(target))g")
                        }
                        .font(.headline)
                        bar
                    }
                } else {
                    HStack(spacing: 10) {
                        label.frame(width: 60, alignment: .leading)
                        bar
                        amount.frame(width: 86, alignment: .trailing)
                    }
                }
            }
            .frame(minHeight: 20)
            .contentShape(Rectangle())
            .scaleEffect(pulseKind == kind ? 1.03 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.7), value: pulseKind)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(MacroTrackingEngine.displayCalories(value)) of \(MacroTrackingEngine.displayCalories(target))")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Double tap to focus this macro")
        .accessibilityAction(named: "Focus") {
            toggle(kind, haptic: false)
        }
        .accessibilityIdentifier("todayMacro\(title)")
    }

    private func checkCompletions(for totals: MacroTotals, haptic: Bool) {
        guard let goal else { return }
        for kind in [MacroGoalKind.calories, .protein, .carbs, .fat] {
            let (value, target) = values(for: kind, goal: goal)
            if target > 0 && value >= target && !completedKinds.contains(kind) {
                completedKinds.insert(kind)
                if haptic { HomeHaptics.ringComplete() }
            }
        }
    }
}
