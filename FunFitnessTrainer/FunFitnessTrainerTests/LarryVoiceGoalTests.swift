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


private final class SessionRefreshURLProtocol: URLProtocol {
    struct Event {
        let path: String
        let query: String?
        let method: String?
        let auth: String?
        let body: Data
    }

    static let lock = NSLock()
    static var events: [Event] = []
    static var refreshStatus = 200
    static var refreshOffline = false
    static var oldTokens: Set<String> = []
    static var rejectOldRequests = false
    static var rejectAllRequests = false
    static var newToken = ""

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        events = []
        refreshStatus = 200
        refreshOffline = false
        oldTokens = []
        rejectOldRequests = false
        rejectAllRequests = false
        newToken = ""
    }

    static var captured: [Event] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                body.append(buffer, count: count)
            }
        }
        let url = request.url!
        let auth = request.value(forHTTPHeaderField: "Authorization")
        Self.lock.lock()
        Self.events.append(Event(path: url.path, query: url.query, method: request.httpMethod, auth: auth, body: body))
        let isRefresh = url.path.hasSuffix("/auth/v1/token")
        var status = 200
        var offline = false
        var responseBody = Data("[]".utf8)
        if isRefresh {
            status = Self.refreshStatus
            offline = Self.refreshOffline
            if status == 200 {
                responseBody = (try? JSONSerialization.data(withJSONObject: [
                    "access_token": Self.newToken,
                    "refresh_token": "rotated-refresh-token",
                    "user": ["id": "00000000-0000-0000-0000-000000000001"],
                ])) ?? Data()
            } else if status == 400 {
                responseBody = Data(#"{"code":400,"error_code":"refresh_token_not_found","msg":"Invalid Refresh Token: Refresh Token Not Found"}"#.utf8)
            } else {
                responseBody = Data(#"{"msg":"Service unavailable"}"#.utf8)
            }
        } else {
            let bearer = auth.map { String($0.dropFirst("Bearer ".count)) } ?? ""
            if Self.rejectAllRequests || (Self.rejectOldRequests && Self.oldTokens.contains(bearer)) {
                status = 401
                responseBody = Data(#"{"message":"JWT expired"}"#.utf8)
            } else if url.path.hasSuffix("/ensure_my_pack") {
                responseBody = Data(#""PACK123""#.utf8)
            } else if url.path.contains("/functions/v1/") {
                responseBody = Data("{}".utf8)
            }
        }
        Self.lock.unlock()

        let finish = {
            if offline {
                self.client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: responseBody)
            self.client?.urlProtocolDidFinishLoading(self)
        }
        if isRefresh {
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.1, execute: finish)
        } else {
            finish()
        }
    }

    override func stopLoading() {}
}

@MainActor
final class SupabaseSessionRefreshTests: XCTestCase {
    private let supabase = SupabaseService.shared
    private let user = "00000000-0000-0000-0000-000000000001"
    private let keys = ["supabaseAccessToken", "supabaseUserId", "supabaseRefreshToken"]
    private var savedDefaults: [String: Any] = [:]
    private var savedToken: String?
    private var savedUser: String?
    private var savedSignedIn = false
    private var mockSession: URLSession!
    private var restoredServices: [SupabaseService] = []

    override func setUp() async throws {
        try await super.setUp()
        savedDefaults = [:]
        for key in keys {
            if let value = UserDefaults.standard.object(forKey: key) { savedDefaults[key] = value }
        }
        savedToken = supabase.accessToken
        savedUser = supabase.userId
        savedSignedIn = supabase.isSignedIn
        supabase.clearSession()
        SessionRefreshURLProtocol.reset()
        SessionRefreshURLProtocol.newToken = try token(expiresIn: 7200, marker: "new")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SessionRefreshURLProtocol.self]
        mockSession = URLSession(configuration: config)
        supabase.urlSession = mockSession
    }

    override func tearDown() async throws {
        restoredServices.forEach { $0.clearSession() }
        restoredServices = []
        supabase.clearSession()
        supabase.accessToken = savedToken
        supabase.userId = savedUser
        supabase.isSignedIn = savedSignedIn
        for (key, value) in savedDefaults { UserDefaults.standard.set(value, forKey: key) }
        supabase.urlSession = .shared
        mockSession.invalidateAndCancel()
        mockSession = nil
        SessionRefreshURLProtocol.reset()
        try await super.tearDown()
    }

    private func token(expiresIn: TimeInterval, marker: String = "old") throws -> String {
        let claims: [String: Any] = [
            "sub": user,
            "role": "authenticated",
            "exp": Date().addingTimeInterval(expiresIn).timeIntervalSince1970,
            "jti": marker,
        ]
        let payload = try JSONSerialization.data(withJSONObject: claims)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJIUzI1NiJ9.\(payload).test-signature"
    }

    @discardableResult
    private func storeSession(expiresIn: TimeInterval) throws -> String {
        let value = try token(expiresIn: expiresIn)
        supabase.saveSession(token: try token(expiresIn: 3600), userId: user, refreshToken: "initial-refresh-token")
        supabase.accessToken = value
        UserDefaults.standard.set(value, forKey: "supabaseAccessToken")
        SessionRefreshURLProtocol.oldTokens = [value]
        return value
    }

    private var refreshes: [SessionRefreshURLProtocol.Event] {
        SessionRefreshURLProtocol.captured.filter { $0.path.hasSuffix("/auth/v1/token") }
    }

    private func requests(_ suffix: String) -> [SessionRefreshURLProtocol.Event] {
        SessionRefreshURLProtocol.captured.filter { $0.path.hasSuffix(suffix) }
    }

    func testNearExpiryRefreshPersistsRotatedTokens() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        try storeSession(expiresIn: 30)
        _ = try await ChallengeService.shared.fetchMyChallenges()

        XCTAssertEqual(refreshes.count, 1)
        let refresh = try XCTUnwrap(refreshes.first)
        XCTAssertEqual(refresh.method, "POST")
        XCTAssertEqual(refresh.query, "grant_type=refresh_token")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: refresh.body) as? [String: String])
        XCTAssertEqual(body["refresh_token"], "initial-refresh-token")

        let fresh = SessionRefreshURLProtocol.newToken
        XCTAssertTrue(supabase.isSignedIn)
        XCTAssertEqual(supabase.accessToken, fresh)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "supabaseAccessToken"), fresh)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "supabaseRefreshToken"), "rotated-refresh-token")
        XCTAssertEqual(requests("/list_my_friend_challenges").map(\.auth), ["Bearer \(fresh)"])
    }

    func testLaunchRenewsExpiredStoredSession() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        try storeSession(expiresIn: -60)
        supabase.clearSession()
        let expired = try token(expiresIn: -60)
        UserDefaults.standard.set(expired, forKey: "supabaseAccessToken")
        UserDefaults.standard.set(user, forKey: "supabaseUserId")
        UserDefaults.standard.set("initial-refresh-token", forKey: "supabaseRefreshToken")

        let restored = SupabaseService()
        restored.urlSession = mockSession
        restoredServices.append(restored)
        XCTAssertTrue(restored.isSignedIn)
        for _ in 0..<100 {
            if restored.accessToken == SessionRefreshURLProtocol.newToken { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(refreshes.count, 1)
        XCTAssertEqual(restored.accessToken, SessionRefreshURLProtocol.newToken)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "supabaseRefreshToken"), "rotated-refresh-token")
    }

    func testRejectedRefreshTokenSignsOut() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        try storeSession(expiresIn: -60)
        SessionRefreshURLProtocol.refreshStatus = 400

        let challenges = try await ChallengeService.shared.fetchMyChallenges()
        XCTAssertTrue(challenges.isEmpty)
        XCTAssertEqual(refreshes.count, 1)
        XCTAssertTrue(requests("/list_my_friend_challenges").isEmpty)
        XCTAssertFalse(supabase.isSignedIn)
        for key in keys {
            XCTAssertNil(UserDefaults.standard.object(forKey: key))
        }
    }

    func testTransientRefreshFailuresKeepSession() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        let expired = try storeSession(expiresIn: -60)

        SessionRefreshURLProtocol.refreshOffline = true
        do {
            _ = try await ChallengeService.shared.fetchMyChallenges()
            XCTFail("Expected a temporary network error")
        } catch {
            XCTAssertEqual(error as? ChallengeFailure, .unavailable)
        }
        XCTAssertTrue(supabase.isSignedIn)
        XCTAssertEqual(supabase.accessToken, expired)

        SessionRefreshURLProtocol.refreshOffline = false
        SessionRefreshURLProtocol.refreshStatus = 503
        do {
            _ = try await PackService.shared.ensurePackCode()
            XCTFail("Expected a temporary server error")
        } catch {
            XCTAssertEqual(error.localizedDescription, SupabaseSessionError.refreshUnavailable.localizedDescription)
        }
        XCTAssertTrue(supabase.isSignedIn)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "supabaseRefreshToken"), "initial-refresh-token")

        SessionRefreshURLProtocol.refreshStatus = 200
        _ = try await ChallengeService.shared.fetchMyChallenges()
        XCTAssertEqual(supabase.accessToken, SessionRefreshURLProtocol.newToken)
        XCTAssertEqual(refreshes.count, 3)
    }

    func testConcurrentRequestsShareOneRefresh() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        try storeSession(expiresIn: -60)

        async let challenges = ChallengeService.shared.fetchMyChallenges()
        async let pack = PackService.shared.ensurePackCode()
        async let feed = PackService.shared.fetchPackFeed()
        _ = try await (challenges, pack, feed)

        XCTAssertEqual(refreshes.count, 1)
        let fresh = SessionRefreshURLProtocol.newToken
        let dataRequests = SessionRefreshURLProtocol.captured.filter { !$0.path.hasSuffix("/auth/v1/token") }
        XCTAssertEqual(dataRequests.count, 3)
        XCTAssertTrue(dataRequests.allSatisfy { $0.auth == "Bearer \(fresh)" })

        // Concurrent 401 responses for the same active token also share one refresh.
        try storeSession(expiresIn: 3600)
        SessionRefreshURLProtocol.lock.withLock {
            SessionRefreshURLProtocol.events = []
            SessionRefreshURLProtocol.rejectOldRequests = true
        }
        async let secondChallenges = ChallengeService.shared.fetchMyChallenges()
        async let secondPack = PackService.shared.ensurePackCode()
        _ = try await (secondChallenges, secondPack)
        XCTAssertEqual(refreshes.count, 1)
    }

    func testUnauthorizedResponseRefreshesAndRetriesOnce() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        let old = try storeSession(expiresIn: 3600)
        SessionRefreshURLProtocol.rejectOldRequests = true

        _ = try await ChallengeService.shared.fetchMyChallenges()
        XCTAssertEqual(refreshes.count, 1)
        XCTAssertEqual(requests("/list_my_friend_challenges").map(\.auth), [
            "Bearer \(old)", "Bearer \(SessionRefreshURLProtocol.newToken)",
        ])

        try storeSession(expiresIn: 3600)
        SessionRefreshURLProtocol.lock.withLock {
            SessionRefreshURLProtocol.events = []
            SessionRefreshURLProtocol.rejectAllRequests = true
        }
        do {
            _ = try await ChallengeService.shared.fetchMyChallenges()
            XCTFail("Expected the second 401 to fail")
        } catch {
            XCTAssertEqual(error as? ChallengeFailure, .unavailable)
        }
        XCTAssertEqual(refreshes.count, 1)
        XCTAssertEqual(requests("/list_my_friend_challenges").count, 2)
        XCTAssertTrue(supabase.isSignedIn)

        // Public Larry requests also retry only once.
        try storeSession(expiresIn: 3600)
        SessionRefreshURLProtocol.lock.withLock { SessionRefreshURLProtocol.events = [] }
        _ = try? await supabase.invokeFunction(name: "trainer-chat", body: [:])
        XCTAssertEqual(refreshes.count, 1)
        XCTAssertEqual(requests("/functions/v1/trainer-chat").count, 2)
    }

    func testSignOutDuringRefreshDoesNotRestoreSession() async throws {
        try XCTSkipUnless(AppConfig.hasBackend, "Backend is not configured")
        try storeSession(expiresIn: -60)
        let pending = Task { @MainActor in await supabase.ensureValidSession() }
        for _ in 0..<100 {
            if !refreshes.isEmpty { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(refreshes.count, 1)
        supabase.clearSession()
        _ = await pending.value

        XCTAssertFalse(supabase.isSignedIn)
        XCTAssertNil(supabase.accessToken)
        XCTAssertNil(UserDefaults.standard.string(forKey: "supabaseRefreshToken"))
    }
}


final class LarryVoiceAnswerTests: XCTestCase {
    func testVoiceChatSpeaksTheModelReply() {
        XCTAssertTrue(LarryReplyAudioPlan.speaksModelReply(fromVoice: true))
        XCTAssertFalse(LarryReplyAudioPlan.speaksModelReply(fromVoice: false))
        XCTAssertFalse(LarryReplyAudioPlan.catchphraseReplacesAnswer)
    }

    func testSenseiCatchphraseAloneIsNotAnAnswer() {
        let heard = "Bow to your sensei, little buddy... I SAID BOW TO YOUR SENSEI, YOU LITTLE BITCH!"
        XCTAssertTrue(LarryAnswerGuard.isCannedOnly(heard))
        XCTAssertTrue(LarryAnswerGuard.isCannedOnly("Bow to your sensei, you little bitch."))
        let real = "Eat that Blizzard and I'm gonna have to call you a chud. You've got 806 left and 65g of protein to hit."
        XCTAssertFalse(LarryAnswerGuard.isCannedOnly(real))
    }

    func testBlizzardCatchphraseIsReplacedWithAVerdict() {
        let heard = "Bow to your sensei, little buddy... I SAID BOW TO YOUR SENSEI, YOU LITTLE BITCH!"
        let user = "I just told Larry on voice chat that I wanted to have a Dairy Queen blizzard. What should I do?"
        let fixed = LarryAnswerGuard.rescuedReply(reply: heard, user: user, caloriesLeft: 806, proteinLeft: 65)
        XCTAssertTrue(fixed.contains("chud"))
        XCTAssertTrue(fixed.contains("806"))
        XCTAssertTrue(fixed.contains("65g"))
        XCTAssertTrue(fixed.lowercased().contains("blizzard"))
        XCTAssertFalse(fixed.lowercased().contains("sensei"))
        XCTAssertFalse(fixed.contains("\u{2014}"))
    }

    func testRealAnswerIsNotRewritten() {
        let reply = "Don't eat a Blizzard, you chud. You've got 806 left."
        let fixed = LarryAnswerGuard.rescuedReply(reply: reply, user: "blizzard", caloriesLeft: 806, proteinLeft: 65)
        XCTAssertEqual(fixed, reply)
    }
}


final class LarryInfernoVoiceTests: XCTestCase {
    func testVoiceChatUsesInfernoAndNeverTheSystemVoice() {
        XCTAssertFalse(LarryVoicePlaybackPlan.usesSystemVoice)
        XCTAssertEqual(LarryVoicePlaybackPlan.functionName, "larry-voice")
        XCTAssertEqual(LarryVoicePlaybackPlan.timeoutSeconds, 8)
        XCTAssertEqual(
            LarryVoicePlaybackPlan.outcome(fromVoice: true, muted: false, infernoReady: true),
            .infernoAudio
        )
    }

    func testFailedOrSlowInfernoStaysQuietInsteadOfPlayingACatchphrase() {
        XCTAssertEqual(
            LarryVoicePlaybackPlan.outcome(fromVoice: true, muted: false, infernoReady: false),
            .silentFallback
        )
        XCTAssertNil(LarryVoicePlaybackPlan.fallbackClipID)
        XCTAssertFalse(LarryVoicePlaybackPlan.playsCatchphraseCloser(after: .silentFallback))
    }

    func testCatchphraseOnlyFollowsTheInfernoReply() {
        XCTAssertTrue(LarryVoicePlaybackPlan.playsCatchphraseCloser(after: .infernoAudio))
        XCTAssertFalse(LarryVoicePlaybackPlan.playsCatchphraseCloser(after: .silent))
    }

    func testTypedChatAndMuteStaySilent() {
        XCTAssertEqual(
            LarryVoicePlaybackPlan.outcome(fromVoice: false, muted: false, infernoReady: true),
            .silent
        )
        XCTAssertEqual(
            LarryVoicePlaybackPlan.outcome(fromVoice: true, muted: true, infernoReady: true),
            .silent
        )
    }
}


final class VoiceDinnerAndFallbackRegressionTests: XCTestCase {
    private func source(_ relative: String) throws -> String {
        let here = URL(fileURLWithPath: #filePath)
        let root = here.deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    func testInfernoFailureNeverPlaysTheBuddyCatchphrase() throws {
        let player = try source("FunFitnessTrainer/Core/Services/LarryVoicePlayer.swift")
        XCTAssertFalse(player.contains("fallbackClipID,\n                trigger"), "fallback must not play a clip")
        XCTAssertFalse(player.contains("lineID: LarryVoicePlaybackPlan.fallbackClipID"))
    }

    func testVoiceDinnerAskShowsTheHeaderAndSpeaksItInInferno() throws {
        let chat = try source("FunFitnessTrainer/Features/Coach/CoachChatView.swift")
        guard let start = chat.range(of: "private func presentDinnerSuggestions") else {
            return XCTFail("presentDinnerSuggestions missing")
        }
        let body = String(chat[start.lowerBound...].prefix(1400))
        XCTAssertTrue(body.contains("if voiceMode {"))
        XCTAssertTrue(body.contains("LarryReplySpeaker.shared.speak(text)"))
        XCTAssertTrue(body.contains("messages.append(ChatBubble(text: text, isUser: false))"))
        XCTAssertTrue(chat.contains("presentDinnerSuggestions(pack, lineID: nil, voiceMode: voiceMode)"))
    }

    func testDinnerHeaderCarriesTheRemainingNumbers() {
        let pack = TrainerService.mealSuggestionPack(
            remaining: MacroTotals(calories: 806, proteinG: 65, carbsG: 80, fatG: 22),
            goal: MacroGoalPayload(calories: 2306, proteinG: 170, carbsG: 230, fatG: 72),
            utterance: "what should I eat for dinner"
        )
        XCTAssertTrue(pack.header.contains("806"), pack.header)
        XCTAssertTrue(pack.header.contains("65"), pack.header)
        XCTAssertFalse(pack.header.contains("\u{2014}"))
    }
}
