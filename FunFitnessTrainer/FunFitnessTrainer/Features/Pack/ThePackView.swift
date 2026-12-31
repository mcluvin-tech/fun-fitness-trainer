import SwiftUI
import UIKit
import SwiftData
import CoreImage.CIFilterBuiltins

struct ThePackView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Meal.loggedAt, order: .reverse) private var allMeals: [Meal]
    @Query private var settingsList: [UserSettings]
    @StateObject private var supabase = SupabaseService.shared

    @State private var packCode: String?
    @State private var members: [PackMemberSummary] = []
    @State private var leaderboard: [PackLeaderboardEntry] = []
    @State private var posts: [PackEatPost] = []
    @State private var reactions: [UUID: PackReactionSummary] = [:]
    @State private var isLoading = true
    @State private var joinCode = ""
    @State private var packMessage: String?
    @State private var showJoin = false
    @State private var showQR = false
    @State private var showSignIn = false
    @State private var copied = false

    private let magenta = Color(red: 1, green: 0.27, blue: 0.67)
    private let cyan = Color(red: 0, green: 0.85, blue: 1)

    /// Debug-only UI test hook: render the signed-in layout with sample pack data.
    private var previewSignedIn: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-UITesting") && args.contains("-UITestingPackSignedIn")
        #else
        return false
        #endif
    }

    private var signedIn: Bool { supabase.isSignedIn || previewSignedIn }
    private var showingSample: Bool { !signedIn || previewSignedIn }

    private var shownMembers: [PackMemberSummary] { showingSample ? PackSampleData.members : members }
    private var shownLeaderboard: [PackLeaderboardEntry] { showingSample ? PackSampleData.leaderboard : leaderboard }
    private var shownPosts: [PackEatPost] { showingSample ? PackSampleData.posts() : posts }
    private var shownCode: String? { showingSample ? PackSampleData.code : packCode }

    private var standings: [PackStanding] { PackShowdownMath.standings(shownLeaderboard) }

    var body: some View {
        NavigationStack {
            ZStack {
                HomeDarkBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerCard
                        codeRow
                        if !signedIn {
                            signInButton
                        }
                        showdownSection
                        recentEatsSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .preferredColorScheme(.dark)
            .navigationTitle("The Pack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await reload() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh pack feed")
                }
            }
            .sheet(isPresented: $showJoin) { joinSheet }
            .sheet(isPresented: $showQR) { qrSheet }
            .sheet(isPresented: $showSignIn) { signInSheet }
            .task { await reload() }
            .onChange(of: supabase.isSignedIn) { _, _ in
                showSignIn = false
                Task { await reload() }
            }
        }
    }

    // MARK: - Header (mockup A)

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("The Pack")
                        .font(.system(size: 34, weight: .black))
                        .foregroundStyle(.white)
                    Text("Share meals with friends.\nExpect Larry to have notes.")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                    memberRow
                        .padding(.top, 6)
                }
                Spacer(minLength: 0)
                Image("LarryVoicePointing")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 118, height: 150)
                    .accessibilityHidden(true)
            }

            HStack(spacing: 10) {
                if let code = shownCode, signedIn {
                    ShareLink(item: PackShowdownMath.inviteMessage(code: code)) {
                        inviteLabel
                    }
                    .accessibilityIdentifier("packInviteButton")
                } else {
                    Button {
                        if !signedIn { showSignIn = true }
                    } label: {
                        inviteLabel
                    }
                    .accessibilityIdentifier("packInviteButton")
                }

                Button {
                    if signedIn { showQR = true } else { showSignIn = true }
                } label: {
                    Image(systemName: "qrcode")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color(red: 0.45, green: 0.12, blue: 0.62))
                        .frame(width: 58, height: 54)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .accessibilityLabel("Show pack QR code")
                .accessibilityIdentifier("packQRButton")
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.55, green: 0.16, blue: 0.86),
                    Color(red: 0.78, green: 0.16, blue: 0.72),
                    Color(red: 0.93, green: 0.20, blue: 0.62),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("packHeaderCard")
    }

    private var inviteLabel: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 17, weight: .bold))
            Text("Invite friends")
                .font(.system(size: 18, weight: .heavy))
        }
        .foregroundStyle(Color(red: 0.45, green: 0.12, blue: 0.62))
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var memberRow: some View {
        let list = shownMembers
        return HStack(spacing: 8) {
            HStack(spacing: -8) {
                ForEach(Array(list.prefix(4).enumerated()), id: \.element.id) { index, member in
                    PackAvatar(name: member.name, size: 30, index: index)
                        .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                }
            }
            Text(memberNames(list))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("packMemberRow")
    }

    private func memberNames(_ list: [PackMemberSummary]) -> String {
        if list.isEmpty { return signedIn ? "Just you so far" : "No pack yet" }
        let names = list.map { $0.isYou ? "You" : $0.name }
        if names.count > 3 {
            return names.prefix(3).joined(separator: ", ") + " +\(names.count - 3)"
        }
        return PackShowdownMath.listNames(names)
    }

    private var codeRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("Your code")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .fixedSize()
                Text(signedIn ? (shownCode ?? "...") : "Sign in")
                    .font(.system(size: 16, weight: .black, design: .monospaced))
                    .foregroundStyle(cyan)
                    .lineLimit(1)
                    .fixedSize()
                if signedIn, let code = shownCode {
                    Button {
                        UIPasteboard.general.string = code
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 13, weight: .bold))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .accessibilityLabel("Copy pack code")
                    .accessibilityIdentifier("packCopyCode")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Spacer(minLength: 0)

            Button {
                if signedIn { showJoin = true } else { showSignIn = true }
            } label: {
                HStack(spacing: 4) {
                    Text("Join another pack")
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                        .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 46)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .accessibilityIdentifier("packJoinAnother")
        }
    }

    private var signInButton: some View {
        Button {
            showSignIn = true
        } label: {
            HStack(spacing: 8) {
                Text("Sign in to start your pack")
                    .font(.system(size: 18, weight: .heavy))
                Image(systemName: "arrow.right")
                    .font(.system(size: 16, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.55, green: 0.16, blue: 0.95), Color(red: 0.95, green: 0.18, blue: 0.62)],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
        }
        .accessibilityIdentifier("packSignInButton")
    }

    // MARK: - Weekly race (mockup B)

    private var showdownSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(!signedIn ? "WEEKLY RACE, SAMPLE PACK" : "WEEKLY RACE")
                        .font(.system(size: 12, weight: .black))
                        .kerning(1)
                        .foregroundStyle(cyan)
                    Text("Protein showdown")
                        .font(.system(size: 26, weight: .black))
                        .foregroundStyle(.white)
                }
                Spacer()
                Text("This week")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.10), in: Capsule())
            }

            if standings.isEmpty {
                Text(isLoading ? "Loading the race..." : "No pack members yet. Invite friends to start the showdown.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else {
                PackPodium(standings: PackShowdownMath.podium(standings))
                    .padding(.top, 6)
            }

            if let callout = PackShowdownMath.callout(for: standings) {
                HStack(spacing: 12) {
                    LarryAvatarView(portrait: .home, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(standings.count >= 2 ? "LARRY'S CALLING OUT LAST PLACE" : "LARRY SAYS")
                            .font(.system(size: 12, weight: .black))
                            .foregroundStyle(Color(red: 0.80, green: 0.16, blue: 0.62))
                        Text(callout)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color(red: 0.12, green: 0.07, blue: 0.18))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color(red: 0.97, green: 0.94, blue: 1.0), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("packLarryCallout")
            }
        }
        .padding(.top, 4)
        .accessibilityIdentifier("packShowdown")
    }

    // MARK: - Recent eats

    private var recentEatsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent eats")
                    .font(.system(size: 22, weight: .black))
                    .foregroundStyle(.white)
                Spacer()
                if !signedIn {
                    Text("Sample pack preview")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }

            if isLoading && shownPosts.isEmpty {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else if shownPosts.isEmpty {
                Text("No pack meals yet this week. Log food and it shows up here.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                ForEach(shownPosts) { post in
                    eatRow(post)
                }
            }
        }
        .padding(.top, 6)
        .accessibilityIdentifier("packRecentEats")
    }

    private func eatRow(_ post: PackEatPost) -> some View {
        let summary = showingSample ? (PackSampleData.reactions[post.id] ?? PackReactionSummary()) : (reactions[post.id] ?? PackReactionSummary())
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                PackAvatar(name: post.memberName, size: 42, index: avatarIndex(post.memberName))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(post.memberName) \u{00B7} \(post.mealName)")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        Text("\(post.calories.formatted(.number.grouping(.automatic))) cal")
                            .foregroundStyle(magenta)
                        Text("\u{00B7}")
                            .foregroundStyle(.white.opacity(0.5))
                        Text("\(post.proteinG)g protein")
                            .foregroundStyle(cyan)
                    }
                    .font(.system(size: 14, weight: .bold))
                }
                Spacer(minLength: 4)
                Text(post.loggedAt, format: .dateTime.hour().minute())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }

            HStack(spacing: 8) {
                ForEach(PackReactionKind.allCases) { kind in
                    reactionButton(post: post, kind: kind, summary: summary)
                }
            }
            .padding(.leading, 54)
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("packEatRow")
    }

    private func reactionButton(post: PackEatPost, kind: PackReactionKind, summary: PackReactionSummary) -> some View {
        let mine = summary.mine.contains(kind)
        let count = summary.count(kind)
        let enabled = post.canReact && signedIn && !showingSample
        return Button {
            Task { await toggle(post: post, kind: kind) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(kind.tint)
                Text(kind.title)
                    .font(.system(size: 13, weight: .bold))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 13, weight: .black))
                }
            }
            .foregroundStyle(mine ? Color.white : Color.white.opacity(0.85))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(mine ? BrandTheme.magenta.opacity(0.55) : Color.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().stroke(mine ? BrandTheme.magenta : Color.white.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(enabled)
        .accessibilityLabel("\(kind.title) \(post.memberName) \(post.mealName), \(count)")
        .accessibilityAddTraits(mine ? .isSelected : [])
    }

    private func avatarIndex(_ name: String) -> Int {
        abs(name.unicodeScalars.reduce(0) { $0 + Int($1.value) }) % 4
    }

    private func toggle(post: PackEatPost, kind: PackReactionKind) async {
        guard post.canReact else { return }
        var summary = reactions[post.id] ?? PackReactionSummary()
        let wasMine = summary.mine.contains(kind)
        if wasMine {
            summary.mine.remove(kind)
            summary.counts[kind] = max(0, summary.count(kind) - 1)
        } else {
            summary.mine.insert(kind)
            summary.counts[kind] = summary.count(kind) + 1
        }
        reactions[post.id] = summary
        let ok = await PackService.shared.setReaction(postID: post.id, kind: kind, on: !wasMine)
        if !ok {
            reactions[post.id] = await PackService.shared.fetchReactions(postIDs: shownPosts.map(\.id))[post.id] ?? PackReactionSummary()
        }
    }

    // MARK: - Sheets

    private var joinSheet: some View {
        NavigationStack {
            ZStack {
                HomeDarkBackground()
                VStack(alignment: .leading, spacing: 14) {
                    Text("Enter a friend's pack code to eat with them in this feed.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                    HStack(spacing: 8) {
                        TextField("Friend's pack code", text: $joinCode)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(size: 18, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityIdentifier("packJoinField")
                        Button("Join") {
                            Task { await joinPackTapped() }
                        }
                        .font(.system(size: 16, weight: .heavy))
                        .buttonStyle(.borderedProminent)
                        .tint(BrandTheme.magenta)
                        .disabled(joinCode.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("packJoinButton")
                    }
                    if let packMessage {
                        Text(packMessage)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(packMessage.hasPrefix("Joined") ? cyan : Color.orange)
                    }
                    Spacer()
                }
                .padding(20)
            }
            .preferredColorScheme(.dark)
            .navigationTitle("Join another pack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showJoin = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var qrSheet: some View {
        NavigationStack {
            ZStack {
                HomeDarkBackground()
                VStack(spacing: 16) {
                    if let code = shownCode, let image = PackQR.image(for: PackShowdownMath.inviteLink(code: code)) {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 240, height: 240)
                            .padding(14)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .accessibilityLabel("QR code for pack invite")
                    }
                    Text("Scan to join, or use code")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Text(shownCode ?? "")
                        .font(.system(size: 32, weight: .black, design: .monospaced))
                        .foregroundStyle(cyan)
                    if let code = shownCode {
                        ShareLink(item: PackShowdownMath.inviteMessage(code: code)) {
                            Label("Share invite", systemImage: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .heavy))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(BrandTheme.magenta)
                    }
                    Spacer()
                }
                .padding(24)
            }
            .preferredColorScheme(.dark)
            .navigationTitle("Pack invite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showQR = false }
                }
            }
        }
        .presentationDetents([.large])
    }

    private var signInSheet: some View {
        NavigationStack {
            ZStack {
                HomeDarkBackground()
                VStack(spacing: 16) {
                    Text("Sign in to start your pack")
                        .font(.title2.weight(.black))
                        .foregroundStyle(.white)
                    Text("Your pack code, invites, and the protein showdown unlock when you sign in.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                    AuthSignInSection()
                    Spacer()
                }
                .padding(24)
            }
            .preferredColorScheme(.dark)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showSignIn = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Data

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        guard !previewSignedIn else { return }
        guard AppConfig.hasBackend, supabase.isSignedIn else {
            packCode = nil
            members = []
            leaderboard = []
            posts = []
            reactions = [:]
            return
        }
        do {
            if try await supabase.renewedUserToken() != nil {
                packCode = try await PackService.shared.ensurePackCode()
            } else {
                packCode = nil
            }
        } catch {
            if !supabase.isSignedIn { packCode = nil }
        }
        if let settings = settingsList.first {
            let goal = GoalCalculator.recommendedMacros(for: settings).proteinG
            await PackService.shared.publishProteinGoal(goal)
        }
        async let m = PackService.shared.fetchMembers()
        async let l = PackService.shared.fetchLeaderboard()
        async let p = PackService.shared.fetchRecentPosts()
        members = await m
        leaderboard = await l
        posts = await p
        reactions = await PackService.shared.fetchReactions(postIDs: posts.map(\.id))
    }

    private func joinPackTapped() async {
        packMessage = nil
        do {
            let code = try await PackService.shared.joinPack(code: joinCode)
            packMessage = "Joined pack \(code). Their meals will show up here."
            joinCode = ""
            await reload()
        } catch {
            packMessage = error.localizedDescription
        }
    }
}

// MARK: - Pieces

struct PackAvatar: View {
    let name: String
    var size: CGFloat = 40
    var index: Int = 0

    private static let palette: [Color] = [
        Color(red: 0.93, green: 0.20, blue: 0.62),
        Color(red: 0.10, green: 0.62, blue: 0.72),
        Color(red: 0.55, green: 0.25, blue: 0.90),
        Color(red: 0.95, green: 0.50, blue: 0.20),
    ]

    var body: some View {
        ZStack {
            Circle().fill(Self.palette[index % Self.palette.count])
            Text(name == "You" ? "Y" : String(name.prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .black))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct PackPodium: View {
    let standings: [PackStanding]

    var body: some View {
        let top = Array(standings.prefix(3))
        HStack(alignment: .bottom, spacing: 10) {
            if top.count == 3 {
                // Classic podium order: 2nd, 1st, 3rd. Ties keep their shared rank badge.
                PackPodiumTile(standing: top[1], leader: top[1].rank == 1)
                PackPodiumTile(standing: top[0], leader: top[0].rank == 1)
                PackPodiumTile(standing: top[2], leader: top[2].rank == 1)
            } else {
                ForEach(top) { standing in
                    PackPodiumTile(standing: standing, leader: standing.rank == 1)
                        .frame(maxWidth: 150)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct PackPodiumTile: View {
    let standing: PackStanding
    let leader: Bool

    private var entry: PackLeaderboardEntry { standing.entry }

    var body: some View {
        VStack(spacing: 6) {
            if leader {
                Image(systemName: "crown.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color(red: 0, green: 0.85, blue: 1))
            }
            ZStack(alignment: .bottomTrailing) {
                PackAvatar(name: entry.name, size: leader ? 78 : 64, index: standing.rank)
                    .overlay(
                        Circle().stroke(
                            leader ? Color(red: 0, green: 0.85, blue: 1) : Color.white.opacity(0.35),
                            lineWidth: leader ? 3 : 2
                        )
                    )
                Text("\(standing.rank)")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(Color(red: 0.12, green: 0.07, blue: 0.18))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white))
            }
            Text(entry.isYou ? "You" : entry.name)
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(1)
            HStack(spacing: 4) {
                Image(systemName: entry.streakDays > 0 ? "flame.fill" : "snowflake")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(entry.streakDays > 0 ? Color(red: 1, green: 0.55, blue: 0.15) : Color(red: 0.55, green: 0.85, blue: 1))
                Text(PackShowdownMath.streakText(entry.streakDays))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            VStack(spacing: 1) {
                Text(PackShowdownMath.percentText(entry.proteinPct))
                    .font(.system(size: entry.proteinPct == nil ? 18 : 28, weight: .black))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("of protein goal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, leader ? 16 : 12)
            .background(
                leader
                    ? AnyShapeStyle(LinearGradient(
                        colors: [Color(red: 0.55, green: 0.16, blue: 0.90), Color(red: 0.42, green: 0.14, blue: 0.78)],
                        startPoint: .top,
                        endPoint: .bottom))
                    : AnyShapeStyle(Color.white.opacity(0.08)),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(leader ? Color(red: 0.75, green: 0.40, blue: 1).opacity(0.7) : Color.white.opacity(0.08), lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Rank \(standing.rank), \(entry.isYou ? "You" : entry.name), \(PackShowdownMath.streakText(entry.streakDays)), \(PackShowdownMath.percentText(entry.proteinPct)) of protein goal")
        .accessibilityIdentifier("packPodium\(standing.rank)")
    }
}

enum PackQR {
    static func image(for string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let context = CIContext()
        guard let cg = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
