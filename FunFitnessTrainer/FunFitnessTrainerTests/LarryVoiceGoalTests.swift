import XCTest
@testable import FunFitnessTrainer

final class LarryClipSelectorTests: XCTestCase {
    private let lines = [
        LarryLine(id: "greet_01", trigger: "greeting", text: "One", file: "greet_01.mp3", durationS: 1, shouting: true),
        LarryLine(id: "greet_02", trigger: "greeting", text: "Two", file: "greet_02.mp3", durationS: 1, shouting: true),
        LarryLine(id: "menu_lunch", trigger: "menu_intro", text: "Check out my menu for lunch.", file: "menu_lunch.mp3", durationS: 1, shouting: false),
        LarryLine(id: "goal_01", trigger: "goal_weight", text: "You gonna make it to your goal", file: "goal_01.mp3", durationS: 1, shouting: true),
    ]

    func testDoesNotRepeatTheSameClipBackToBack() {
        let first = LarryClipSelector.pick(trigger: "greeting", from: lines, avoiding: [])
        let second = LarryClipSelector.pick(trigger: "greeting", from: lines, avoiding: [first?.id ?? ""])
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first?.id, second?.id)
    }

    func testUnknownLineIDFallsBackToTheTrigger() {
        let picked = LarryClipSelector.resolve(lineID: "not_a_real_clip", trigger: "goal_weight", lines: lines, avoiding: [])
        XCTAssertEqual(picked?.id, "goal_01")
    }

    func testKnownLineIDIsUsed() {
        let picked = LarryClipSelector.resolve(lineID: "menu_lunch", trigger: "greeting", lines: lines, avoiding: [])
        XCTAssertEqual(picked?.id, "menu_lunch")
    }

    func testLunchAskMapsToTheLunchClip() {
        XCTAssertEqual(LarryClipSelector.menuTriggerID(for: "what should I eat for lunch?"), "menu_lunch")
        XCTAssertEqual(LarryClipSelector.menuTriggerID(for: "dinner ideas"), "menu_dinner")
    }

    func testOldChatJSONWithoutLineIDStillDecodes() throws {
        let json = #"{"reply":"Logged it."}"#.data(using: .utf8)!
        let response = try JSONDecoder().decode(TrainerChatResponse.self, from: json)
        XCTAssertEqual(response.reply, "Logged it.")
        XCTAssertNil(response.line_id)
        XCTAssertNil(response.card)
    }

    func testChatJSONReadsLineIDAndMenuCard() throws {
        let json = """
        {"reply":"Check out my menu for lunch.","line_id":"menu_lunch","card":{"type":"menu","title":"Lunch","items":[{"name":"Chicken rice bowl","cal":620,"protein":48}]}}
        """.data(using: .utf8)!
        let response = try JSONDecoder().decode(TrainerChatResponse.self, from: json)
        XCTAssertEqual(response.line_id, "menu_lunch")
        XCTAssertEqual(response.card?.items.first?.cal, 620)
        XCTAssertEqual(response.card?.items.first?.protein, 48)
    }
}

final class GoalPopupGateTests: XCTestCase {
    func testShowsOncePerDayAndSkipsWhenAnotherReactionIsUp() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = Date(timeIntervalSince1970: 1_700_000_000)
        let key = GoalPopupGate.dayKey(today, calendar: calendar)
        XCTAssertTrue(GoalPopupGate.shouldPresent(now: today, lastShownDay: nil, hasGoal: true, otherReactionVisible: false, calendar: calendar))
        XCTAssertFalse(GoalPopupGate.shouldPresent(now: today, lastShownDay: key, hasGoal: true, otherReactionVisible: false, calendar: calendar))
        XCTAssertFalse(GoalPopupGate.shouldPresent(now: today, lastShownDay: nil, hasGoal: true, otherReactionVisible: true, calendar: calendar))
        XCTAssertFalse(GoalPopupGate.shouldPresent(now: today, lastShownDay: nil, hasGoal: false, otherReactionVisible: false, calendar: calendar))
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        XCTAssertTrue(GoalPopupGate.shouldPresent(now: tomorrow, lastShownDay: key, hasGoal: true, otherReactionVisible: false, calendar: calendar))
    }

    func testProgressAndCountdownUseTheStartingWeight() {
        let start = GoalWeightMath.kilograms(fromLb: 210)
        let current = GoalWeightMath.kilograms(fromLb: 198)
        let goal = GoalWeightMath.kilograms(fromLb: 180)
        XCTAssertEqual(GoalWeightMath.toGo(currentKg: current, goalKg: goal, imperial: true), 18)
        XCTAssertEqual(GoalWeightMath.progress(startKg: start, currentKg: current, goalKg: goal), 0.4, accuracy: 0.02)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6))!
        let target = calendar.date(from: DateComponents(year: 2027, month: 3, day: 13))!
        XCTAssertEqual(GoalWeightMath.daysUntil(target, now: now, calendar: calendar), 97)
        XCTAssertEqual(GoalWeightMath.countdown(eventName: "Spring break", days: 97), "Spring break in 97 days")
    }

    func testRulerSnapsToHalfStepsInsideTheRange() {
        XCTAssertEqual(GoalWeightSetupMath.snap(180.2), 180, accuracy: 0.001)
        XCTAssertEqual(GoalWeightSetupMath.snap(180.3), 180.5, accuracy: 0.001)
        XCTAssertEqual(GoalWeightSetupMath.snap(49), 50, accuracy: 0.001)
        XCTAssertEqual(GoalWeightSetupMath.snap(900, upper: 450), 450, accuracy: 0.001)
    }

    func testGapLabelSaysLoseOrGain() {
        XCTAssertEqual(GoalWeightSetupMath.gapLabel(current: 198, goal: 180, unit: "lb"), "18 lb to lose")
        XCTAssertEqual(GoalWeightSetupMath.gapLabel(current: 180, goal: 190, unit: "lb"), "10 lb to gain")
        XCTAssertEqual(GoalWeightSetupMath.gapLabel(current: 180, goal: 180, unit: "lb"), "Holding steady")
    }

    func testPaceUsesTheDaysUntilTheDate() {
        let pace = GoalWeightSetupMath.pacePerWeek(current: 198, goal: 180, days: 96)
        XCTAssertEqual(pace, 18 / (96.0 / 7), accuracy: 0.01)
        XCTAssertFalse(GoalWeightSetupMath.isAggressive(pacePerWeek: pace, losing: true))
        XCTAssertTrue(GoalWeightSetupMath.isAggressive(pacePerWeek: 2.4, losing: true))
        XCTAssertEqual(GoalWeightSetupMath.pacePerWeek(current: 198, goal: 180, days: 0), 0, accuracy: 0.001)
    }
}

final class LarryHangRegressionTests: XCTestCase {
    func testVoiceHandoffIsAcceptedWhileThinking() {
        XCTAssertTrue(
            LarrySendGate.canAccept(
                text: "what else should I eat for breakfast today",
                isLoading: false,
                isThinking: true,
                continuingVoiceTurn: true
            )
        )
    }

    func testTypedSendStaysBlockedWhileThinking() {
        XCTAssertFalse(
            LarrySendGate.canAccept(
                text: "what else should I eat for breakfast today",
                isLoading: false,
                isThinking: true,
                continuingVoiceTurn: false
            )
        )
    }

    func testBreakfastSuggestionQuestionIsAnOpenMealAsk() {
        XCTAssertTrue(TrainerService.isOpenMealAsk("what else should I eat for breakfast today"))
        let pack = TrainerService.mealSuggestionPack(
            remaining: MacroTotals(calories: 1800, proteinG: 140, carbsG: 160, fatG: 50),
            goal: MacroGoalPayload(calories: 2200, proteinG: 160, carbsG: 200, fatG: 70),
            utterance: "what else should I eat for breakfast today"
        )
        XCTAssertFalse(pack.spoken.isEmpty)
        XCTAssertFalse(pack.plates.isEmpty)
    }

    func testThinkingFallbackCopyHasNoEmDashAndOffersRetry() {
        XCTAssertFalse(LarryThinkingFallback.line.contains("\u{2014}"))
        XCTAssertTrue(LarryThinkingFallback.line.localizedCaseInsensitiveContains("retry"))
        XCTAssertEqual(LarryThinkingFallback.timeoutSeconds, 24)
    }
}


private final class GuestSessionURLProtocol: URLProtocol {
    static let lock = NSLock()
    static var requests: [URLRequest] = []
    static var rejectUserTokens = false

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        requests = []
        rejectUserTokens = false
    }

    static var captured: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let auth = request.value(forHTTPHeaderField: "Authorization") ?? ""
        let reject = Self.rejectUserTokens && auth != "Bearer \(AppConfig.supabaseAnonKey ?? "")"
        Self.lock.unlock()

        let path = request.url?.path ?? ""
        var status = 200
        var body = "[]"
        if reject {
            status = 401
            body = #"{"message":"JWT expired"}"#
        } else if path.hasSuffix("/get_friend_challenge") {
            body = #"{"found":false}"#
        } else if path.hasSuffix("/profiles") {
            body = "[]"
        } else if path.hasSuffix("/ensure_my_pack") || path.hasSuffix("/join_pack") {
            body = #""PACK123""#
        } else if path.contains("/functions/v1/") {
            body = "{}"
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
final class SignedOutBackendTests: XCTestCase {
    private let supabase = SupabaseService.shared
    private let inviteToken = "abcdefghijklmnop"
    private let keys = ["supabaseAccessToken", "supabaseUserId", "supabaseRefreshToken"]
    private var savedDefaults: [String: Any] = [:]
    private var savedToken: String?
    private var savedUser: String?
    private var savedSignedIn = false
    private var mockSession: URLSession!

    override func setUp() async throws {
        try await super.setUp()
        savedDefaults = [:]
        for key in keys {
            if let value = UserDefaults.standard.object(forKey: key) { savedDefaults[key] = value }
        }
        savedToken = supabase.accessToken
        savedUser = supabase.userId
        savedSignedIn = supabase.isSignedIn
        GuestSessionURLProtocol.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GuestSessionURLProtocol.self]
        mockSession = URLSession(configuration: config)
        supabase.urlSession = mockSession
        supabase.clearSession()
    }

    override func tearDown() async throws {
        supabase.clearSession()
        supabase.accessToken = savedToken
        supabase.userId = savedUser
        supabase.isSignedIn = savedSignedIn
        for (key, value) in savedDefaults { UserDefaults.standard.set(value, forKey: key) }
        supabase.urlSession = .shared
        mockSession.invalidateAndCancel()
        mockSession = nil
        GuestSessionURLProtocol.reset()
        try await super.tearDown()
    }

    private func token(expiresIn: TimeInterval = 3600, role: String = "authenticated") throws -> String {
        let claims: [String: Any] = [
            "sub": "00000000-0000-0000-0000-000000000001",
            "role": role,
            "exp": Date().addingTimeInterval(expiresIn).timeIntervalSince1970,
        ]
        let payload = try JSONSerialization.data(withJSONObject: claims)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJIUzI1NiJ9.\(payload).test-signature"
    }

    private func assertSignedOutSession(_ state: String) {
        supabase.accessToken = state
        supabase.userId = "00000000-0000-0000-0000-000000000001"
        supabase.isSignedIn = true
        UserDefaults.standard.set(state, forKey: "supabaseAccessToken")
        UserDefaults.standard.set(supabase.userId, forKey: "supabaseUserId")
    }

    private func assertPrivateCallsAreSkipped(file: StaticString = #filePath, line: UInt = #line) async throws {
        let challenges = try await ChallengeService.shared.fetchMyChallenges()
        XCTAssertTrue(challenges.isEmpty, file: file, line: line)
        let pack = try await PackService.shared.ensurePackCode()
        XCTAssertNil(pack, file: file, line: line)
        let feed = try await PackService.shared.fetchPackFeed()
        XCTAssertTrue(feed.isEmpty, file: file, line: line)
        await PackService.shared.shareMeal(name: "Eggs", calories: 140, proteinG: 12, loggedAt: Date())
        try await supabase.syncTrainerVoice("default")
        let voice = try await supabase.fetchTrainerVoice()
        XCTAssertNil(voice, file: file, line: line)
        try await supabase.refreshCurrentUserId()

        do {
            _ = try await ChallengeService.shared.createChallenge()
            XCTFail("Creating a challenge should require sign-in", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ChallengeFailure, .notSignedIn, file: file, line: line)
        }
        do {
            _ = try await ChallengeService.shared.acceptChallenge(inviteToken: inviteToken)
            XCTFail("Accepting a challenge should require sign-in", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ChallengeFailure, .notSignedIn, file: file, line: line)
        }
        do {
            _ = try await PackService.shared.joinPack(code: "PACK123")
            XCTFail("Joining a pack should require sign-in", file: file, line: line)
        } catch {
            XCTAssertEqual(error.localizedDescription, "Sign in under Settings to get your code and see real pack meals.", file: file, line: line)
        }
        XCTAssertTrue(GuestSessionURLProtocol.captured.isEmpty, file: file, line: line)
        XCTAssertFalse(supabase.isSignedIn, file: file, line: line)
    }

    func testSignedOutSkipsSignInOnlyRequests() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        try await assertPrivateCallsAreSkipped()
    }

    func testExpiredSessionSkipsSignInOnlyRequestsAndBecomesSignedOut() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        let expired = try token(expiresIn: -60)
        assertSignedOutSession(expired)
        let restored = SupabaseService()
        XCTAssertFalse(restored.isSignedIn)
        XCTAssertNil(restored.accessToken)
        XCTAssertNil(UserDefaults.standard.string(forKey: "supabaseAccessToken"))

        assertSignedOutSession(expired)
        try await assertPrivateCallsAreSkipped()
        XCTAssertNil(supabase.accessToken)
        XCTAssertNil(UserDefaults.standard.string(forKey: "supabaseAccessToken"))
    }

    func testOnlyActiveUserTokensCountAsAuthenticated() throws {
        let now = Date()
        XCTAssertTrue(SupabaseSessionCheck.isActive(try token(), now: now))
        XCTAssertFalse(SupabaseSessionCheck.isActive(nil, now: now))
        XCTAssertFalse(SupabaseSessionCheck.isActive("", now: now))
        XCTAssertFalse(SupabaseSessionCheck.isActive("not-a-token", now: now))
        XCTAssertFalse(SupabaseSessionCheck.isActive(try token(expiresIn: -1), now: now))
        XCTAssertFalse(SupabaseSessionCheck.isActive(try token(role: "anon"), now: now))
    }

    func testSignedInRequestsStillSendUserToken() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        let active = try token()
        supabase.saveSession(token: active, userId: "00000000-0000-0000-0000-000000000001")
        XCTAssertTrue(supabase.isSignedIn)

        _ = try await ChallengeService.shared.fetchMyChallenges()
        let code = try await PackService.shared.ensurePackCode()
        XCTAssertEqual(code, "PACK123")
        await PackService.shared.shareMeal(name: "Eggs", calories: 140, proteinG: 12, loggedAt: Date())
        _ = try await PackService.shared.fetchPackFeed()

        let requests = GuestSessionURLProtocol.captured
        XCTAssertEqual(requests.map { $0.url!.lastPathComponent }, [
            "list_my_friend_challenges", "ensure_my_pack", "pack_meal_posts", "pack_meal_posts",
        ])
        for request in requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(active)")
        }
    }

    func testPublicFeaturesUsePublicKeyWithoutActiveSession() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        assertSignedOutSession(try token(expiresIn: -60))
        let preview = try await ChallengeService.shared.fetchChallenge(inviteToken: inviteToken)
        XCTAssertNil(preview)
        _ = try await supabase.invokeFunction(name: "trainer-chat", body: [:])

        let requests = GuestSessionURLProtocol.captured
        XCTAssertEqual(requests.map { $0.url!.lastPathComponent }, ["get_friend_challenge", "trainer-chat"])
        for request in requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(AppConfig.supabaseAnonKey ?? "")")
        }
    }

    func testRevokedSessionFallsBackToSignedOut() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        GuestSessionURLProtocol.rejectUserTokens = true
        supabase.saveSession(token: try token(), userId: "00000000-0000-0000-0000-000000000001")

        let challenges = try await ChallengeService.shared.fetchMyChallenges()
        XCTAssertTrue(challenges.isEmpty)
        XCTAssertFalse(supabase.isSignedIn)
        _ = try await ChallengeService.shared.fetchMyChallenges()
        XCTAssertEqual(GuestSessionURLProtocol.captured.count, 1)

        supabase.saveSession(token: try token(), userId: "00000000-0000-0000-0000-000000000001")
        _ = try await supabase.invokeFunction(name: "trainer-chat", body: [:])
        XCTAssertFalse(supabase.isSignedIn)
        XCTAssertEqual(GuestSessionURLProtocol.captured.count, 3)
        XCTAssertEqual(
            GuestSessionURLProtocol.captured.last?.value(forHTTPHeaderField: "Authorization"),
            "Bearer \(AppConfig.supabaseAnonKey ?? "")"
        )
    }
}
