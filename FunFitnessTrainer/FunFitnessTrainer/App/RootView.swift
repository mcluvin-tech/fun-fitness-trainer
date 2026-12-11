import SwiftUI
import SwiftData
import PhotosUI
import UIKit

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var appState: AppState
    @Query private var settingsList: [UserSettings]
    @Query private var meals: [Meal]

    private var needsOnboarding: Bool {
        !appState.hasCompletedOnboarding || settingsList.isEmpty
    }

    var body: some View {
        Group {
            if needsOnboarding {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
        .task {
            await SubscriptionService.shared.refreshEntitlements()
            appState.isPro = SubscriptionService.shared.isPro
        }
        .onChange(of: SubscriptionService.shared.isPro) { _, pro in
            appState.isPro = pro
        }
        .onChange(of: settingsList.count) { _, count in
            if count == 0, appState.hasCompletedOnboarding {
                appState.hasCompletedOnboarding = false
            }
        }
        .onAppear {
            if settingsList.isEmpty, appState.hasCompletedOnboarding {
                appState.hasCompletedOnboarding = false
            }
        }
        .task(id: appState.hasCompletedOnboarding) {
            await refreshMealRemindersIfReady()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refreshMealRemindersIfReady() }
        }
        .onChange(of: meals.map(\.id)) { _, _ in
            Task { await refreshMealRemindersIfReady() }
        }
    }

    private func refreshMealRemindersIfReady() async {
        guard appState.hasCompletedOnboarding, !settingsList.isEmpty else { return }
        await NotificationService.shared.refreshMealReminders()
    }
}

// MARK: - Floating tab shell

enum HomeTab: Hashable {
    case today
    case larry
    case progress
}

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState
    @State private var tab: HomeTab = .today
    @State private var showLogFood = false
    @State private var showCamera = false
    @State private var showBarcodeScanner = false
    @State private var showManual = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var pendingImage: UIImage?
    @State private var pendingBarcode = ""
    @State private var showConfirm = false
    @State private var pendingBarcodeScan: PendingBarcodeScan?
    @State private var pendingLogFoodAction: MainTabLogAction?

    var body: some View {
        tabShell
            .modifier(TabShellLifecycle(tab: $tab))
            .modifier(TabShellPresentations(
                tab: $tab,
                showLogFood: $showLogFood,
                showCamera: $showCamera,
                showBarcodeScanner: $showBarcodeScanner,
                showManual: $showManual,
                pickedItem: $pickedItem,
                pendingImage: $pendingImage,
                pendingBarcode: $pendingBarcode,
                showConfirm: $showConfirm,
                pendingBarcodeScan: $pendingBarcodeScan,
                pendingLogFoodAction: $pendingLogFoodAction
            ))
    }

    private var tabShell: some View {
        ZStack(alignment: .bottom) {
            tabPages
            tabPillOverlay
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: appState.larryReaction != nil)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: tab)
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(.dark)
    }

    private var tabPages: some View {
        ZStack {
            DashboardView(
                embeddedInTabs: true,
                onRequestLog: { showLogFood = true },
                onOpenLarry: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        tab = .larry
                    }
                }
            )
            .opacity(tab == .today ? 1 : 0)
            .allowsHitTesting(tab == .today)
            .accessibilityHidden(tab != .today)

            CoachChatView(
                showsCloseButton: false,
                isActive: tab == .larry,
                onReturnHome: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        tab = .today
                    }
                },
                onCamera: { showCamera = true }
            )
            .opacity(tab == .larry ? 1 : 0)
            .allowsHitTesting(tab == .larry)
            .accessibilityHidden(tab != .larry)

            if tab == .progress {
                MenuView(showsDismissButton: false, title: "Progress")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: tab)
    }

    /// The pill floats over the pages. Today and Progress add their own bottom scroll margin
    /// (`TabPillMetrics.clearance`) so nothing sits under it. Larry's screen stays full bleed.
    @ViewBuilder
    private var tabPillOverlay: some View {
        if appState.larryReaction == nil, tab != .larry {
            ThreeTabPill(selection: $tab)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

enum TabPillMetrics {
    /// Pill height plus its bottom padding and a little air.
    static let clearance: CGFloat = 96
}

private struct TabShellLifecycle: ViewModifier {
    @EnvironmentObject private var appState: AppState
    @Binding var tab: HomeTab

    func body(content: Content) -> some View {
        content
        .onAppear {
            if appState.openLarryChatOnNextAppear {
                appState.openLarryChatOnNextAppear = false
                tab = .larry
            }
            appState.presentIncomingChallengeIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openLarryFromReminder)) { _ in
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                tab = .larry
            }
            LarryVoicePlayer.shared.play(trigger: "friday_booze")
        }
        .onChange(of: appState.openLarryChatOnNextAppear) { _, open in
            if open {
                appState.openLarryChatOnNextAppear = false
                tab = .larry
            }
        }
        .onChange(of: appState.focusTodayTab) { _, focus in
            if focus {
                appState.focusTodayTab = false
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    tab = .today
                }
            }
        }
    }
}

private struct TabShellPresentations: ViewModifier {
    @EnvironmentObject private var appState: AppState
    @Binding var tab: HomeTab
    @Binding var showLogFood: Bool
    @Binding var showCamera: Bool
    @Binding var showBarcodeScanner: Bool
    @Binding var showManual: Bool
    @Binding var pickedItem: PhotosPickerItem?
    @Binding var pendingImage: UIImage?
    @Binding var pendingBarcode: String
    @Binding var showConfirm: Bool
    @Binding var pendingBarcodeScan: PendingBarcodeScan?
    @Binding var pendingLogFoodAction: MainTabLogAction?

    func body(content: Content) -> some View {
        content
        .sheet(isPresented: $appState.showChallengeAccept, onDismiss: {
            appState.noteChallengeSheetDismissed()
        }) {
            ChallengeAcceptView()
        }
        .sheet(isPresented: $showLogFood, onDismiss: handleLogFoodSheetDismiss) {
            LogFoodSheet(
                pickedItem: $pickedItem,
                onCamera: { pendingLogFoodAction = .camera },
                onBarcode: { pendingLogFoodAction = .barcode },
                onManual: { pendingLogFoodAction = .manual }
            )
        }
        .fullScreenCover(isPresented: $showCamera, onDismiss: {
            if !pendingBarcode.isEmpty {
                pendingBarcodeScan = PendingBarcodeScan(pendingBarcode)
                pendingBarcode = ""
            } else if pendingImage != nil {
                showConfirm = true
            }
        }) {
            CameraCaptureView(onBarcode: { pendingBarcode = $0 }) { image in
                pendingImage = image
            }
        }
        .fullScreenCover(isPresented: $showBarcodeScanner, onDismiss: {
            if !pendingBarcode.isEmpty {
                pendingBarcodeScan = PendingBarcodeScan(pendingBarcode)
                pendingBarcode = ""
            }
        }) {
            BarcodeScannerView { code in
                pendingBarcode = code
            }
        }
        .onChange(of: pickedItem) { _, item in
            Task {
                guard item != nil else { return }
                if let data = try? await item?.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await MainActor.run {
                        pendingImage = image
                        pickedItem = nil
                        if showLogFood {
                            pendingLogFoodAction = .confirmPhoto
                        } else {
                            showConfirm = true
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showConfirm) {
            if let img = pendingImage {
                MealConfirmView(image: img) {
                    pendingImage = nil
                    appState.recordScan()
                }
            }
        }
        .sheet(item: $pendingBarcodeScan) { scan in
            BarcodeMealConfirmView(barcode: scan.code) {
                pendingBarcodeScan = nil
                appState.recordScan()
            }
        }
        .sheet(isPresented: $showManual) {
            ManualMealEntryView()
        }
        .fullScreenCover(item: $appState.larryReaction) { snapshot in
            LarryReactsView(
                snapshot: snapshot,
                onDone: {
                    appState.larryReaction = nil
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        tab = .today
                    }
                },
                onTalkToLarry: {
                    appState.larryReaction = nil
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        tab = .larry
                    }
                }
            )
        }
    }

    private func handleLogFoodSheetDismiss() {
        guard let action = pendingLogFoodAction else { return }
        pendingLogFoodAction = nil
        switch action {
        case .camera:
            showCamera = true
        case .barcode:
            if RuntimeEnvironment.isCameraAvailable {
                showBarcodeScanner = true
            } else {
                pendingBarcodeScan = PendingBarcodeScan()
            }
        case .manual:
            showManual = true
        case .confirmPhoto:
            if pendingImage != nil {
                showConfirm = true
            }
        }
    }
}

private enum MainTabLogAction {
    case camera, barcode, manual, confirmPhoto
}

struct ThreeTabPill: View {
    @Binding var selection: HomeTab

    var body: some View {
        HStack(spacing: 2) {
            pillTab(.today, title: "Today", systemImage: "circle.grid.cross")
            pillTab(.larry, title: "Larry", systemImage: nil)
            pillTab(.progress, title: "Progress", systemImage: "chart.line.uptrend.xyaxis")
        }
        .padding(5)
        .background {
            Capsule(style: .continuous)
                .fill(BrandTheme.homeActionBar)
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
        }
    }

    private func pillTab(_ tab: HomeTab, title: String, systemImage: String?) -> some View {
        let selected = selection == tab
        return Button {
            HomeHaptics.soft()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                selection = tab
            }
        } label: {
            HStack(spacing: 6) {
                if tab == .larry {
                    LarryAvatarView(portrait: .intense, size: 28)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.body.weight(selected ? .semibold : .regular))
                        .symbolVariant(selected ? .fill : .none)
                }
                if selected {
                    Text(title)
                        .font(.caption.weight(.semibold))
                }
            }
            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.55))
            .padding(.horizontal, selected ? 12 : 10)
            .padding(.vertical, 8)
            .background {
                if selected {
                    Capsule(style: .continuous)
                        .fill(BrandTheme.purple.opacity(0.85))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
