import Foundation

/// Network calls for the Pack hybrid: members, weekly leaderboard, protein goal sharing, reactions.
extension PackService {
    private func authorizedRequest(path: String, query: [URLQueryItem] = [], method: String = "GET") async throws -> URLRequest? {
        guard AppConfig.hasBackend, let base = AppConfig.supabaseURL else { return nil }
        let token: String?
        do {
            token = try await SupabaseService.shared.renewedUserToken()
        } catch {
            return nil
        }
        guard let token else { return nil }
        let url = base.appendingPathComponent(path).appending(queryItems: query)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let anon = AppConfig.supabaseAnonKey { request.setValue(anon, forHTTPHeaderField: "apikey") }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func rpc(_ function: String, body: [String: Any]) async throws -> Data? {
        guard var request = try await authorizedRequest(path: "rest/v1/rpc/\(function)", method: "POST") else { return nil }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await SupabaseService.shared.sessionData(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
        return data
    }

    /// Shares your daily protein goal so pack mates can see your percent of goal. Only the weekly aggregate is exposed.
    func publishProteinGoal(_ grams: Double) async {
        guard grams > 0, let userId = SupabaseService.shared.userId else { return }
        guard var request = try? await authorizedRequest(
            path: "rest/v1/profiles",
            query: [URLQueryItem(name: "id", value: "eq.\(userId)")],
            method: "PATCH"
        ) else { return }
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["protein_goal_g": grams.rounded()])
        _ = try? await SupabaseService.shared.sessionData(for: request)
    }

    func fetchMembers() async -> [PackMemberSummary] {
        guard let data = try? await rpc("pack_member_list", body: [:]) else { return [] }
        struct Row: Decodable {
            let user_id: String
            let display_name: String?
            let is_you: Bool
        }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [] }
        return rows.map {
            PackMemberSummary(
                id: $0.user_id,
                name: $0.is_you ? "You" : ($0.display_name ?? "Pack member"),
                isYou: $0.is_you
            )
        }
    }

    func fetchLeaderboard(now: Date = Date()) async -> [PackLeaderboardEntry] {
        let calendar = Calendar.current
        let iso = ISO8601DateFormatter()
        let body: [String: Any] = [
            "week_start": iso.string(from: PackInterestingPostBuilder.startOfWeek(now)),
            "day_start": iso.string(from: calendar.startOfDay(for: now)),
            "days_elapsed": PackShowdownMath.daysElapsedThisWeek(now: now, calendar: calendar),
        ]
        guard let data = try? await rpc("pack_weekly_leaderboard", body: body) else { return [] }
        struct Row: Decodable {
            let user_id: String
            let display_name: String?
            let is_you: Bool
            let protein_g: Double?
            let protein_pct: Int?
            let streak_days: Int?
        }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [] }
        return rows.map {
            PackLeaderboardEntry(
                id: $0.user_id,
                name: $0.is_you ? "You" : ($0.display_name ?? "Pack member"),
                isYou: $0.is_you,
                proteinG: $0.protein_g ?? 0,
                proteinPct: $0.protein_pct,
                streakDays: $0.streak_days ?? 0
            )
        }
    }

    /// This week's individual pack meals, newest first.
    func fetchRecentPosts() async -> [PackEatPost] {
        let iso = ISO8601DateFormatter().string(from: PackInterestingPostBuilder.startOfWeek())
        guard let request = try? await authorizedRequest(
            path: "rest/v1/pack_meal_posts",
            query: [
                URLQueryItem(name: "select", value: "id,meal_name,calories,protein_g,logged_at,user_id,profiles(display_name)"),
                URLQueryItem(name: "logged_at", value: "gte.\(iso)"),
                URLQueryItem(name: "order", value: "logged_at.desc"),
                URLQueryItem(name: "limit", value: "40"),
            ]
        ) else { return [] }
        guard let (data, response) = try? await SupabaseService.shared.sessionData(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
        struct Profile: Decodable { let display_name: String? }
        struct Row: Decodable {
            let id: UUID
            let meal_name: String
            let calories: Double
            let protein_g: Double
            let logged_at: String
            let user_id: String
            let profiles: Profile?
        }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [] }
        let myId = SupabaseService.shared.userId
        let parser = ISO8601DateFormatter()
        return rows.map { row in
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let date = parser.date(from: row.logged_at) ?? {
                parser.formatOptions = [.withInternetDateTime]
                return parser.date(from: row.logged_at) ?? Date()
            }()
            let mine = row.user_id == myId
            return PackEatPost(
                id: row.id,
                memberName: mine ? "You" : (row.profiles?.display_name ?? "Pack member"),
                mealName: row.meal_name,
                calories: MacroTrackingEngine.displayCalories(row.calories),
                proteinG: MacroTrackingEngine.displayGrams(row.protein_g),
                loggedAt: date,
                isYou: mine,
                canReact: true
            )
        }
    }

    func fetchReactions(postIDs: [UUID]) async -> [UUID: PackReactionSummary] {
        guard !postIDs.isEmpty else { return [:] }
        let list = postIDs.map(\.uuidString).joined(separator: ",")
        guard let request = try? await authorizedRequest(
            path: "rest/v1/pack_post_reactions",
            query: [
                URLQueryItem(name: "select", value: "post_id,user_id,reaction"),
                URLQueryItem(name: "post_id", value: "in.(\(list))"),
            ]
        ) else { return [:] }
        guard let (data, response) = try? await SupabaseService.shared.sessionData(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [:] }
        struct Row: Decodable {
            let post_id: UUID
            let user_id: String
            let reaction: String
        }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [:] }
        let myId = SupabaseService.shared.userId
        var result: [UUID: PackReactionSummary] = [:]
        for row in rows {
            guard let kind = PackReactionKind(rawValue: row.reaction) else { continue }
            var summary = result[row.post_id] ?? PackReactionSummary()
            summary.counts[kind, default: 0] += 1
            if row.user_id == myId { summary.mine.insert(kind) }
            result[row.post_id] = summary
        }
        return result
    }

    /// Adds or removes your reaction. Returns false if the server rejected it.
    func setReaction(postID: UUID, kind: PackReactionKind, on: Bool) async -> Bool {
        guard let userId = SupabaseService.shared.userId else { return false }
        if on {
            guard var request = try? await authorizedRequest(path: "rest/v1/pack_post_reactions", method: "POST") else { return false }
            request.setValue("resolution=ignore-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
            request.httpBody = try? JSONSerialization.data(withJSONObject: [
                "post_id": postID.uuidString,
                "user_id": userId,
                "reaction": kind.rawValue,
            ])
            guard let (_, response) = try? await SupabaseService.shared.sessionData(for: request),
                  let http = response as? HTTPURLResponse else { return false }
            return (200...299).contains(http.statusCode)
        } else {
            guard var request = try? await authorizedRequest(
                path: "rest/v1/pack_post_reactions",
                query: [
                    URLQueryItem(name: "post_id", value: "eq.\(postID.uuidString)"),
                    URLQueryItem(name: "user_id", value: "eq.\(userId)"),
                    URLQueryItem(name: "reaction", value: "eq.\(kind.rawValue)"),
                ],
                method: "DELETE"
            ) else { return false }
            request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            guard let (_, response) = try? await SupabaseService.shared.sessionData(for: request),
                  let http = response as? HTTPURLResponse else { return false }
            return (200...299).contains(http.statusCode)
        }
    }
}
