import SwiftUI

struct GoalWeightCard: View {
    var snapshot: GoalWeightSnapshot
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    LarryAvatarView(portrait: .happy, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GOAL WEIGHT")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(BrandTheme.teal)
                        Text(tagline)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(BrandTheme.homePrimaryText)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(snapshot.displayCurrent)")
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .foregroundStyle(BrandTheme.homePrimaryText)
                        Text("NOW \(snapshot.unitLabel)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(BrandTheme.homeTertiaryText)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(snapshot.displayToGo) \(snapshot.unitLabel) to go")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(BrandTheme.magenta)
                        Text("\(snapshot.displayGoal) \(snapshot.unitLabel) GOAL")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(BrandTheme.teal)
                    }
                }
                ProgressView(value: snapshot.progress)
                    .tint(BrandTheme.teal)
                if let date = snapshot.targetDate {
                    Text(GoalWeightMath.countdown(
                        eventName: snapshot.eventName,
                        days: GoalWeightMath.daysUntil(date)
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BrandTheme.homeSecondaryText)
                }
            }
            .padding(14)
            .background(BrandTheme.homeCardSolid, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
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

    init(settings: UserSettings, onClose: @escaping () -> Void) {
        self.settings = settings
        self.onClose = onClose
        let imperial = settings.usesImperialUnits
        _current = State(initialValue: Double(GoalWeightMath.display(settings.weightKg, imperial: imperial)))
        _goal = State(initialValue: Double(GoalWeightMath.display(settings.effectiveGoalWeightKg, imperial: imperial)))
        _eventName = State(initialValue: settings.goalEventName ?? "")
        _date = State(initialValue: settings.goalTargetDate ?? Date().addingTimeInterval(60 * 60 * 24 * 90))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Set your goal")
                    .font(.title2.weight(.heavy))
                Text("Larry will keep this pinned on Today.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                stepper("Current", value: $current)
                stepper("Goal", value: $goal)
                TextField("What's it for? Optional", text: $eventName)
                    .textFieldStyle(.roundedBorder)
                DatePicker("Target date", selection: $date, displayedComponents: .date)
                Button("Save goal") { save() }
                    .buttonStyle(.borderedProminent)
                    .tint(BrandTheme.magenta)
                    .frame(maxWidth: .infinity)
                Spacer()
            }
            .padding(20)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onClose)
                }
            }
        }
    }

    private func stepper(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Button { value.wrappedValue = max(50, value.wrappedValue - 1) } label: { Image(systemName: "minus") }
            Text("\(Int(value.wrappedValue)) \(settings.usesImperialUnits ? "lb" : "kg")")
                .font(.headline.monospacedDigit())
                .frame(width: 90)
            Button { value.wrappedValue += 1 } label: { Image(systemName: "plus") }
        }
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
