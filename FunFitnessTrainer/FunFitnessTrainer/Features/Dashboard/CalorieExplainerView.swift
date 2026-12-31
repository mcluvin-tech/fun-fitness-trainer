import SwiftUI

/// Mockup C: Larry walks through where today's calorie number comes from.
struct CalorieExplainerView: View {
    @Bindable var settings: UserSettings
    let content: CalorieSheetContent

    private let cardFill = Color(red: 43 / 255, green: 31 / 255, blue: 62 / 255).opacity(0.92)
    private let cardStroke = Color.white.opacity(0.09)
    private let muted = Color(red: 0.79, green: 0.74, blue: 0.87)
    private let stepLabel = Color(red: 0.80, green: 0.74, blue: 0.87)
    private let cutPink = Color(red: 1.0, green: 0.33, blue: 0.70)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            larryIntro
            steps
            splitCard
            budgetCard
            Text(content.footer)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(red: 0.73, green: 0.67, blue: 0.80))
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .accessibilityIdentifier("caloriesSheetFooter")
        }
    }

    private var larryIntro: some View {
        HStack(alignment: .center, spacing: 8) {
            Image("LarryVoiceScowl")
                .resizable()
                .scaledToFit()
                .frame(width: 84, height: 88)
                .shadow(color: .black.opacity(0.4), radius: 8, y: 6)
                .accessibilityLabel(LarryMcQuade.name)
            Text(content.speech)
                .font(.system(size: 21, weight: .black))
                .foregroundStyle(Color(red: 0.13, green: 0.06, blue: 0.18))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 22,
                        bottomLeadingRadius: 6,
                        bottomTrailingRadius: 22,
                        topTrailingRadius: 22,
                        style: .continuous
                    )
                    .fill(Color(red: 0.96, green: 0.93, blue: 1.0))
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("caloriesSheetSpeech")
        }
    }

    private var steps: some View {
        VStack(spacing: 8) {
            stepRow(1, content.burn, final: false, id: "caloriesSheetStep1")
            stepRow(2, content.adjustment, final: false, id: "caloriesSheetStep2")
            stepRow(3, content.number, final: true, id: "caloriesSheetStep3")
        }
    }

    private func stepRow(_ index: Int, _ step: CalorieSheetContent.Step, final: Bool, id: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text("\(index)")
                .font(.system(size: 14, weight: .black))
                .foregroundStyle(final ? Color(red: 0.61, green: 0.08, blue: 0.49) : Color.white)
                .frame(width: 29, height: 29)
                .background(Circle().fill(final ? Color.white : Color.white.opacity(0.10)))

            VStack(alignment: .leading, spacing: 3) {
                Text(step.title.uppercased())
                    .font(.system(size: 12, weight: .black))
                    .tracking(0.8)
                    .foregroundStyle(final ? Color.white : stepLabel)
                Text(step.detail)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(final ? Color.white : Color(red: 0.93, green: 0.90, blue: 0.96))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 3) {
                Text(step.value)
                    .font(.system(size: final ? 38 : 30, weight: .black))
                    .tracking(-1)
                    .foregroundStyle(step.accentValue && !final ? cutPink : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("cal/day")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(final ? Color.white : stepLabel)
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, final ? 10 : 8)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(final
                      ? AnyShapeStyle(LinearGradient(
                            colors: [
                                Color(red: 0.49, green: 0.09, blue: 0.50),
                                Color(red: 0.65, green: 0.07, blue: 0.47),
                                Color(red: 0.68, green: 0.07, blue: 0.49),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                      : AnyShapeStyle(cardFill))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(final ? Color(red: 1, green: 0.51, blue: 0.80).opacity(0.6) : Color.white.opacity(0.08), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private func macroColor(_ name: String) -> Color {
        switch name {
        case "Protein": return BrandTheme.neonBlue
        case "Carbs": return BrandTheme.teal
        default: return BrandTheme.purple
        }
    }

    private var splitCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(content.splitTitle)
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(BrandTheme.homePrimaryText)
                Spacer()
                Text("Share of calories")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(muted)
            }

            GeometryReader { geo in
                let visible = content.macros.filter { $0.percent > 0 }
                let gaps = CGFloat(max(visible.count - 1, 0)) * 3
                let width = max(geo.size.width - gaps, 0)
                HStack(spacing: 3) {
                    ForEach(visible) { macro in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(macroColor(macro.name))
                            .frame(width: width * CGFloat(macro.percent) / 100)
                    }
                }
            }
            .frame(height: 17)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.top, 10)

            HStack(alignment: .top, spacing: 8) {
                ForEach(content.macros) { macro in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Circle().fill(macroColor(macro.name)).frame(width: 8, height: 8)
                            Text(macro.name)
                                .font(.system(size: 13, weight: .heavy))
                                .foregroundStyle(BrandTheme.homePrimaryText)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(macro.grams)g")
                                .font(.system(size: 22, weight: .black))
                                .foregroundStyle(BrandTheme.homePrimaryText)
                            Text("\(macro.percent)%")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 10)

            Text(content.splitNote)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 0.79, green: 0.74, blue: 0.84))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(cardStroke, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("caloriesSheetSplit")
    }

    private var budgetCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(content.budgetTitle)
                .font(.system(size: 17, weight: .black))
                .foregroundStyle(BrandTheme.homePrimaryText)
            Text(content.budgetSubtitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 0.79, green: 0.74, blue: 0.84))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 4) {
                ForEach(content.budgetOptions) { option in
                    Button {
                        settings.calorieNudgeKcal = Double(option.nudge)
                    } label: {
                        VStack(spacing: 1) {
                            Text(grouped(option.calories))
                                .font(.system(size: 16, weight: .black))
                            Text(option.label)
                                .font(.system(size: 11.5, weight: .bold))
                                .opacity(option.isSelected ? 1 : 0.8)
                        }
                        .foregroundStyle(option.isSelected ? Color.white : Color(red: 0.91, green: 0.87, blue: 0.95))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(option.isSelected ? Color(red: 0.63, green: 0.13, blue: 0.94) : Color.clear)
                        )
                        .opacity(option.isEnabled ? 1 : 0.35)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!option.isEnabled)
                    .accessibilityLabel(option.nudge == 0
                        ? "Plan, \(grouped(option.calories)) calories"
                        : "\(option.nudge) less, \(grouped(option.calories)) calories")
                    .accessibilityAddTraits(option.isSelected ? .isSelected : [])
                    .accessibilityIdentifier("caloriesBudget\(option.nudge)")
                }
            }
            .padding(4)
            .background(Color(red: 0.09, green: 0.05, blue: 0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 8)

            if let note = content.customNudgeNote {
                Text(note)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(muted)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(cardStroke, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("caloriesSheetBudget")
    }
}
