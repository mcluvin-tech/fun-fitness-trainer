import SwiftUI

// MARK: - Log again cards (mockup A)

/// Splits a logged food into the small brand line and the bold name on a "Log again" card.
enum LogAgainCopy {
    struct Lines: Equatable {
        let brand: String?
        let title: String
    }

    static func lines(name: String, brand: String?) -> Lines {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let brand = brand?.trimmingCharacters(in: .whitespacesAndNewlines), !brand.isEmpty {
            var title = cleanName
            if title.lowercased().hasPrefix(brand.lowercased()), title.count > brand.count {
                let rest = String(title.dropFirst(brand.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: " ,:-\u{2013}"))
                if !rest.isEmpty { title = rest }
            }
            return Lines(brand: brand, title: title)
        }
        // Barcode logs often store "Brand, Product". Split only when the brand part is short.
        if let comma = cleanName.firstIndex(of: ",") {
            let head = String(cleanName[..<comma]).trimmingCharacters(in: .whitespaces)
            let tail = String(cleanName[cleanName.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            if !head.isEmpty, !tail.isEmpty, head.count <= 28, !head.contains(where: \.isNumber) {
                return Lines(brand: head, title: tail)
            }
        }
        return Lines(brand: nil, title: cleanName)
    }

    static func calories(_ value: Double) -> String {
        "\(Int(value.rounded()).formatted(.number.grouping(.automatic))) cal"
    }

    static func protein(_ value: Double) -> String {
        "\(Int(value.rounded()))g protein"
    }

    /// Two cards on short phones (16e, SE), three on taller ones.
    static func cardLimit(forScreenHeight height: CGFloat) -> Int {
        height < 860 ? 2 : 3
    }
}

struct LogAgainArt: Equatable {
    var photoData: Data?
    var imageURL: URL?
    var brand: String?
}

/// Vertical "Log again" cards. Each + logs that food with the same quick-add logic as the old chips.
struct LogAgainList: View {
    let foods: [QuickAddFood]
    let art: (QuickAddFood) -> LogAgainArt
    let onAdd: (QuickAddFood) -> Void

    private let magenta = Color(red: 1, green: 0.27, blue: 0.67)
    private let cyan = Color(red: 0, green: 0.85, blue: 1)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                Text("Log again")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(.white)
                Spacer()
                Text("Tap + to add")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("larryLogAgainHeader")

            ForEach(foods) { food in
                card(food)
            }
        }
        .padding(.horizontal, 16)
    }

    private func card(_ food: QuickAddFood) -> some View {
        let info = art(food)
        let lines = LogAgainCopy.lines(name: food.name, brand: info.brand)
        return HStack(spacing: 12) {
            thumbnail(food, info)
            VStack(alignment: .leading, spacing: 2) {
                if let brand = lines.brand {
                    Text(brand)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
                Text(lines.title)
                    .font(.system(size: 16.5, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) {
                    Text(LogAgainCopy.calories(food.calories))
                        .foregroundStyle(magenta)
                    Text("\u{00B7}")
                        .foregroundStyle(.white.opacity(0.5))
                    Text(LogAgainCopy.protein(food.proteinG))
                        .foregroundStyle(cyan)
                }
                .font(.system(size: 13.5, weight: .bold))
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button { onAdd(food) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color(red: 0.86, green: 0.66, blue: 1))
                    .frame(width: 44, height: 44)
                    .background(Color(red: 0.36, green: 0.16, blue: 0.55).opacity(0.75), in: Circle())
                    .overlay(Circle().stroke(Color(red: 0.75, green: 0.45, blue: 1).opacity(0.55), lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quick add \(food.name), \(QuickAddPicker.chipLabel(food))")
            .accessibilityIdentifier("larryLogAgainAdd")
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("larryLogAgainCard")
    }

    @ViewBuilder
    private func thumbnail(_ food: QuickAddFood, _ info: LogAgainArt) -> some View {
        Group {
            if let data = info.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let url = info.imageURL {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder(food)
                    }
                }
            } else {
                placeholder(food)
            }
        }
        .frame(width: 50, height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityHidden(true)
    }

    private func placeholder(_ food: QuickAddFood) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.36, green: 0.18, blue: 0.58), Color(red: 0.20, green: 0.10, blue: 0.34)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            FoodSymbolIcon(name: food.name, size: 21)
        }
    }
}

/// Compact bottom-center dock: camera, mic, keyboard, grouped for one thumb.
struct ThumbControlDock<Mic: View>: View {
    let showKeyboard: Bool
    let cameraDisabled: Bool
    let onCamera: () -> Void
    let onKeyboard: () -> Void
    @ViewBuilder let mic: () -> Mic

    var body: some View {
        HStack(spacing: 6) {
            sideButton(
                symbol: "camera.fill",
                label: "Photograph food",
                action: onCamera
            )
            .disabled(cameraDisabled)

            mic()

            sideButton(
                symbol: showKeyboard ? "keyboard.chevron.compact.down" : "keyboard",
                label: showKeyboard ? "Hide keyboard" : "Type a message",
                action: onKeyboard
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(red: 0.13, green: 0.09, blue: 0.21).opacity(0.96), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("larryControlDock")
    }

    private func sideButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
